# Worked example — real verification session

Actual commands and outputs against release `v0.1.3`
(digest `sha256:42a97b3a8ee23bd62571c0b5fbad6c21d16f1e8e8ba407b925f58c47cb8bf544`),
run from a laptop with nothing but `cosign.pub` and registry read access.

```bash
IMG=ghcr.io/rahulxf-ghl/supply-chain-poc@sha256:42a97b3a8ee23bd62571c0b5fbad6c21d16f1e8e8ba407b925f58c47cb8bf544
```

## 1. What supply-chain artifacts exist on this image?

```
$ cosign tree $IMG
📦 Supply Chain Security Related artifacts for an image
└── 💾 Attestations (.att)
   ├── 🍒 sha256:7f4643cd…   (SBOM attestation)
   └── 🍒 sha256:daceaaaa…   (provenance attestation)
└── 🔐 Signatures (.sig)
   └── 🍒 sha256:42a8c0ee…
```

## 2. Is it ours? (signature)

```
$ cosign verify --key cosign.pub --insecure-ignore-tlog $IMG
Verification for …supply-chain-poc@sha256:42a97b… --
  - The cosign claims were validated
  - The signatures were verified against the specified public key
[{"critical":{"image":{"docker-manifest-digest":"sha256:42a97b3a8ee2…"},
  "type":"cosign container image signature"}}]
```

## 3. What's inside it? (SBOM)

```
$ cosign download attestation --predicate-type https://spdx.dev/Document $IMG \
    | jq -r '.payload' | base64 -d | jq '.predicate.packages[] | {name, versionInfo}'
base-files    12.4+deb12u15
media-types   10.0.0
netbase       6.4
stdlib        go1.25.13
tzdata        2026b-0+deb12u1
github.com/rahulxf-ghl/supply-chain-poc
```

The entire image is six packages — that is the whole attack surface, signed.
(From v0.2.0 the app pulls real dependencies — chi, uuid, zerolog — so the SBOM
shows a realistic module list.)

## 4. The Log4j drill

```
$ … | jq -r '.predicate.packages[].name' | grep -i tzdata
"tzdata"
```

"Which images contain package X" is a query, not a fire drill.

## 5. Who built it? (provenance, signature-verified)

```
$ cosign verify-attestation --key cosign.pub --insecure-ignore-tlog \
    --type slsaprovenance $IMG | jq -r '.payload' | base64 -d | jq '.predicate'
{
  "builder":   { "id": "https://github.com/actions/runner" },
  "invocation": {
    "configSource": {
      "uri": "git+https://github.com/rahulxf-ghl/supply-chain-poc",
      "digest": { "sha1": "677090f72ae18939779ff9177573eeafbfc849e4" },
      "entryPoint": "release"
    },
    "environment": {
      "runUrl": "https://github.com/rahulxf-ghl/supply-chain-poc/actions/runs/31825057475"
    }
  }
}
```

Repo, commit, and workflow run — verifiable offline against the public key.

## 6. The admission test on Kubernetes (kind + Kyverno)

Setup per README (kind cluster, Kyverno, `ghcr-pull` secrets in `default` and
`kyverno` namespaces, then the policy):

```
$ kubectl apply -f k8s/kyverno-verify-policy.yaml
$ kubectl apply -f k8s/deployment.yaml
```

Real result — the signed deployment schedules, the unsigned one is denied at
admission:

```
deployment.apps/poc-app created
Error from server: admission webhook "mutate.kyverno.svc-fail" denied the request:

resource Deployment/default/poc-app-unsigned was blocked due to the following policies

require-ci-signature:
  autogen-verify-ci-signature: 'failed to verify image
    ghcr.io/rahulxf-ghl/supply-chain-poc:unsigned:
    .attestors[0].entries[0].keys: no signatures found'

$ kubectl get pods
NAME                       READY   STATUS    RESTARTS   AGE
poc-app-54d749b6f8-8v47f   1/1     Running   0          7s

$ kubectl port-forward svc/poc-app 8080:8080 &
$ curl localhost:8080/version
{"service":"supply-chain-poc","version":"v0.1.1"}
```

The `:unsigned` tag is a real, pullable image in the same registry — rejected
purely because it carries no signature from our key. Same behavior Binary
Authorization gives on GKE, regardless of who applies the manifest.

## 7. Key-compromise drill (executed) — full transcript

Scenario: assume `COSIGN_PRIVATE_KEY` leaked. Goal: revoke, stay available,
re-establish trust, recover. Everything below was actually run; outputs are real.

### Step 1 — Revoke: new keypair, policy trusts ONLY the new key

```
$ mv cosign.key cosign.key.compromised          # old key is dead to us
$ export COSIGN_PASSWORD=$(openssl rand -base64 24)
$ cosign generate-key-pair
Public key written to cosign.pub

$ printf '%s' "$COSIGN_PASSWORD" | gh secret set COSIGN_PASSWORD
$ gh secret set COSIGN_PRIVATE_KEY < cosign.key      # CI rotated

# embed the NEW public key in k8s/kyverno-verify-policy.yaml, then:
$ kubectl apply -f k8s/kyverno-verify-policy.yaml
clusterpolicy.kyverno.io/require-ci-signature configured
```

Trust is now revoked: every existing image was signed with the old key, and the
cluster no longer accepts it.

### Step 2 — Prove it fails closed (without killing what's running)

```
$ kubectl rollout restart deploy/poc-app
$ kubectl get rs -l app=poc-app -o wide
poc-app-6975498c6c   1   1   1   15m   ...v0.2.0@sha256:3c8640…   ← OLD pod still serving
poc-app-6c94987bb    1   0   0   8s    ...v0.2.0@sha256:3c8640…   ← NEW pods can't be created

$ kubectl get events --field-selector reason=FailedCreate
Warning  FailedCreate  replicaset/poc-app-6c94987bb
  Error creating: admission webhook "mutate.kyverno.svc-fail" denied the request: ...
```

The important nuance: admission blocks **new pod creation** only — the running
pod keeps serving. New workloads blocked, availability preserved.

### Step 3 — Re-sign the known-good digest (from CI, never a laptop)

"Known-good" = the digest's provenance attestation matches a real CI run.
The `resign` workflow signs a given digest with the current (new) key:

```
$ gh workflow run resign.yml -f digest=sha256:3c8640d1ac18762b1e7cc992a2e4aef037606b14ddba0d848dc9abf4ec5e57f1
$ gh run watch   # → success

$ cosign verify --key cosign.pub --insecure-ignore-tlog \
    ghcr.io/rahulxf-ghl/supply-chain-poc@sha256:3c8640d1…
Verification for … --
  - The signatures were verified against the specified public key   ← NEW key
```

### Step 4 — Recover

```
$ kubectl rollout restart deploy/poc-app
$ kubectl rollout status deploy/poc-app
deployment "poc-app" successfully rolled out

$ kubectl get pods -l app=poc-app
poc-app-66b7d49499-zh67q   1/1   Running

$ curl localhost:8080/version     # via port-forward
{"service":"supply-chain-poc","version":"v0.2.0"}
```

### Timeline & production note

Whole drill: **~5 minutes**. Same runbook in production, with one upgrade:
a Cloud KMS key cannot be copied, so "compromise" can only be a stolen IAM
identity invoking KMS — and every sign op is in Cloud Audit Logs. "Which
digests are known-good" becomes a log query instead of manual CI-run matching.
