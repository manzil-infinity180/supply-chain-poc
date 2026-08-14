# Static Go binary on distroless/static — certs, tzdata, and the nonroot user
# (uid 65532) come from the base; there is no shell, no package manager.
FROM golang:1.25-alpine@sha256:3eb6c2b3db8d55e38537302edb510b4417f8a115efbd5906d131ceba9468e29a AS builder

ARG VERSION=dev
WORKDIR /src
COPY go.mod ./
COPY . .
RUN CGO_ENABLED=0 GOOS=linux \
    go build -trimpath -ldflags="-w -s -X main.version=${VERSION}" -o /out/app .

FROM gcr.io/distroless/static-debian12:nonroot@sha256:1b7b9f0f0e0a1d2155f531db587cc48ec26aaf97ab64364225f5bf18a054e66a

COPY --from=builder /out/app /app
EXPOSE 8080
ENTRYPOINT ["/app"]
