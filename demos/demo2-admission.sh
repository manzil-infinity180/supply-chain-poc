#!/bin/bash
# Demo 2 — admission enforcement with Kyverno on kind:
# policy deploy → unsigned image REJECTED (with the denial event) → signed image runs.
cd "$(dirname "$0")/.." || exit 1
source demos/_lib.sh

CTX="--context kind-supply-chain-poc"
SIGNED="ghcr.io/rahulxf-ghl/supply-chain-poc:v0.2.0@sha256:3c8640d1ac18762b1e7cc992a2e4aef037606b14ddba0d848dc9abf4ec5e57f1"
UNSIGNED="ghcr.io/rahulxf-ghl/supply-chain-poc:unsigned"

say "Admission enforcement demo: only images signed by OUR key may run."
say "The enforcement point is the Kyverno ClusterPolicy — public key embedded."
run "kubectl $CTX get clusterpolicy"

say "The policy: verifyImages pinned to cosign.pub, Enforce mode, digest rewriting."
run "grep -A6 'verifyImages:' k8s/kyverno-verify-policy.yaml | head -12"

say "(Re)apply it — idempotent."
run "kubectl $CTX apply -f k8s/kyverno-verify-policy.yaml"

say "ATTACK: try to run an UNSIGNED image. It's real and pullable in OUR"
say "registry — but it carries no signature from our key."
run "kubectl $CTX run pirate --image=$UNSIGNED 2>&1 | head -8"

say "Denied at admission — the pod never existed. The API said no."
run "kubectl $CTX get pod pirate 2>&1 | head -2"

say "Now the SIGNED image, pinned by digest — same cluster, same policy."
run "kubectl $CTX run legit --image=$SIGNED --overrides='{\"spec\":{\"imagePullSecrets\":[{\"name\":\"ghcr-pull\"}]}}'"

say "Signature verified at admission -> the pod schedules and runs."
run "kubectl $CTX wait --for=condition=ready pod/legit --timeout=90s"
run "kubectl $CTX get pod legit"

say "Same registry, same cluster, same person applying. Only the signature decided."
run "kubectl $CTX delete pod legit --wait=false"
sleep 2
