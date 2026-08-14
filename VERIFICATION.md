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

## 7. Key-compromise drill (executed)

Simulated a leaked `COSIGN_PRIVATE_KEY` and ran the runbook end to end:

1. **Revoke**: new keypair generated; Kyverno policy updated to trust ONLY the
   new public key. Old key discarded.
2. **Fail closed, stay up**: `rollout restart` → the new ReplicaSet was denied
   at admission (`FailedCreate` — old signature no longer trusted) while the
   existing pod kept serving traffic. New workloads blocked, availability kept.
3. **Re-sign known-good**: the `resign` workflow (workflow_dispatch, digest
   input) signed `sha256:3c8640…` with the new key from CI — the key never
   touched a laptop. `cosign verify` against the new public key passes.
4. **Recover**: rollout succeeded; `/version` → v0.2.0 under the new key.

Elapsed: ~5 minutes. In production the same drill applies with one upgrade:
Cloud KMS audit logs would enumerate everything signed during the incident
window, so "known-good" is a log query instead of manual CI-run matching.
