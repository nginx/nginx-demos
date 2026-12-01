# The distributions tests/ci.sh pipes nginx.sh into, one stage each, so Renovate keeps their
# digests current. Ubuntu 26.04 and Alpine 3.24 are the newest releases nginx.sh supports.
FROM ubuntu:26.04@sha256:d66b366dac61b575bee2aef07e9c26e8070096fbe84a3d4d3eb0da069b5d76db AS ubuntu

FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS alpine
