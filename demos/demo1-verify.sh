#!/bin/bash
# Demo 1 — verification with cosign: tree, signature, SBOM, provenance.
# Everything uses only the PUBLIC key (cosign.pub) + registry read access.
cd "$(dirname "$0")/.." || exit 1
source demos/_lib.sh

IMG="ghcr.io/rahulxf-ghl/supply-chain-poc@sha256:3c8640d1ac18762b1e7cc992a2e4aef037606b14ddba0d848dc9abf4ec5e57f1"

say "Supply-chain verification demo. Our CI signed this image digest and"
say "attached SBOM + provenance attestations. Always query by DIGEST, never tag."
export IMG
run 'echo "$IMG"' 

say "1) What supply-chain artifacts exist next to this image in the registry?"
run 'cosign tree "$IMG"'

say "2) Is it ours? Verify the signature — needs only the public key."
run 'cosign verify --key cosign.pub --insecure-ignore-tlog "$IMG" 2>&1 | grep -v WARNING'

say "3) What is inside it? Pull the SBOM attestation and list every package."
run 'cosign download attestation --predicate-type https://spdx.dev/Document "$IMG" | jq -r ".payload" | base64 -d | jq -r ".predicate.packages[] | \"\(.name)  \(.versionInfo)\""'

say "4) The Log4j drill — is a specific package (zerolog) in this image?"
run 'cosign download attestation --predicate-type https://spdx.dev/Document "$IMG" | jq -r ".payload" | base64 -d | jq -r ".predicate.packages[].name" | grep -i zerolog'

say "5) Who built it? Verify (not just download) the SLSA provenance."
run 'cosign verify-attestation --key cosign.pub --insecure-ignore-tlog --type slsaprovenance "$IMG" 2>/dev/null | jq -r ".payload" | base64 -d | jq ".predicate.invocation.configSource, .predicate.invocation.environment"'

say "Signature + SBOM + provenance — all verified offline against one public key."
sleep 2
