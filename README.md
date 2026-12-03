[![Project Status: Active – The project has reached a stable, usable state and is being actively developed.](https://www.repostatus.org/badges/latest/active.svg)](https://www.repostatus.org/#active)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/nginx/nginx-demos/badge)](https://securityscorecards.dev/viewer/?uri=github.com/nginx/nginx-demos)
[![Community Support](https://badgen.net/badge/support/community/cyan?icon=awesome)](/SUPPORT.md)
[![Community Forum](https://img.shields.io/badge/community-forum-009639?logo=discourse&link=https%3A%2F%2Fcommunity.nginx.org)](https://community.nginx.org)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.1-4baaaa.svg)](/CODE_OF_CONDUCT.md)

# NGINX Demos

This repository contains a collection of curated and updated NGINX demos covering NGINX offerings.

## Repository Structure

The demos are divided by NGINX product offering into unique distinct folders. Each folder then contains one or more demos covering various use cases within the respective product offering.

Each demo might have unique deployment requirements. Please refer to each individual README for more details.

## Available Demos

### NGINX

|Title|Description|Owner|
|-----|-----------|-----|
|[NGINX advanced healthchecks](nginx/advanced-healthchecks/)|Advanced active healthchecks for NGINX Plus|@fabriziofiorucci|
|[NGINX AI Proxy](nginx/ai-proxy)|Configure NGINX as a simple AI proxy|@pleshakov|
|[NGINX API gateway](nginx/api-gateway/)|Configure NGINX as an API gateway|@alessfg|
|[NGINX API steering](nginx/api-steering/)|NGINX as an API gateway using an external data source for authentication, authorization and steering|@fabriziofiorucci|
|[NGINX Consul service discovery module](nginx/ngx_http_consul_service_discovery_module/)|A native C NGINX module the provides consul service discovery|@fabriziofiorucci|
|[NGINX DNS parser module](nginx/ngx_stream_dns_module/)|A native C NGINX module that parses the DNS protocol|@fabriziofiorucci|
|[NGINX Docker image builder](nginx/docker-image-builder/)|Tool to build several Docker images for NGINX Plus, F5 WAF for NGINX, NGINX Agent|@fabriziofiorucci|
|[NGINX get.nginx.org installer](nginx/get-nginx-org/)|One-line installer for NGINX Open Source from the nginx.org packages, with pinned signing keys|@alessfg|
|[NGINX greylist module](nginx/ngx_http_greylist_module/)|A native C dynamic module for open-source NGINX that provides pattern-based rate limiting with automatic client greylisting|@fabriziofiorucci|
|[NGINX MCP Gateway Mission Control](nginx/mcp-gateway-mission-control/)|NGINX as a gateway for Model Context Protocol (MCP) traffic, with tool-level RBAC, per-tool rate limiting and MCP-aware observability using njs, OpenTelemetry, Prometheus and Grafana|@mkingst|
|[NGINX multicloud gateway](nginx/multicloud-gateway/)|NGINX setup for URI-based kubernetes traffic routing|@fabriziofiorucci|
|[NGINX RADIUS parser module](nginx/ngx_stream_radius_module/)|A native C NGINX module that parses RADIUS authentication and accounting packets in the stream context, populating NGINX variables with all AVP (Attribute-Value Pair) fields defined in RFC 2865 and RFC 2866, including full Vendor-Specific Attribute (VSA) support with loadable vendor dictionaries|@fabriziofiorucci|
|[NGINX service discovery](nginx/nginx-service-discovery/)|Consul-compatible service discovery implemented with NGINX + njs|@fabriziofiorucci|
|[NGINX SOAP REST](nginx/soap-to-rest/)|Example NGINX configuration to translate between SOAP and REST|@fabriziofiorucci|

### NGINX Gateway Fabric (NGF)

|Title|Description|Owner|
|-----|-----------|-----|
|[NGINX Gateway Fabric inference governance with Kyverno](nginx-gateway-fabric/inference-governance-with-kyverno/)|Kyverno CEL policies that govern AI inference traffic on NGINX Gateway Fabric and the Gateway API Inference Extension: model access, GPU cost attribution and failure modes, with the KyvernoCon NA 2026 slides and recordings|@alessfg @ciarams87|
|[NGINX Gateway Fabric traffic splitting](nginx-gateway-fabric/traffic-splitting/)|Simple overview of configuring NGINX Gateway Fabric to route traffic within Kubernetes|@sjberman|
|[NGINX Gateway Fabric with NVIDIA NemoClaw](nginx-gateway-fabric/nemoclaw/)|An NVIDIA NemoClaw agent on Kubernetes whose sandbox policy sends every call through NGINX Gateway Fabric, which checks the agent's model key, caps GPU load, logs each call, accepts its uploads, and balances an InferencePool of small models, on a local kind cluster|@alessfg|

### NGINX Ingress Controller (NIC)

|Title|Description|Owner|
|-----|-----------|-----|
|[NGINX Ingress Controller deployment](nginx-ingress-controller/ingress-deployment/)|Simple overview of deploying and configuring NGINX Ingress Controller|TBD|

### NGINX Instance Manager (NIM)

|Title|Description|Owner|
|-----|-----------|-----|
|[NGINX Instance Manager Docker deployment](nginx-instance-manager/docker-deployment/)|Tool to build unprivileged docker images for NGINX Instance Manager|@fabriziofiorucci|

### NGINX Workshops

|Title|Description|Owner|
|-----|-----------|-----|
|[NGINX Basics](nginx-workshops/README.md)|A 101 level introduction to NGINX|TBD|
|[NGINX Ingress Controller](nginx-workshops/README.md)|Learn everything you need to get started with NGINX Ingress Controller and its capabilities|TBD|
|[NGINXaaS for Azure](nginx-workshops/README.md)|Learn everything you need to get started with NGINX as a Service for Azure (NGINXaaS) and its capabilities|TBD|
|[NGINX One Console](nginx-workshops/README.md)|Learn everything you need to get started with NGINX One Console and its capabilities|TBD|
|[NGINX Ingress Controller Lab](nginx-workshops/README.md)|NGINX Ingress Controller lab|@fabriziofiorucci|
|[NGINX Gateway Fabric Lab](nginx-workshops/README.md)|NGINX Gateway Fabric lab|@fabriziofiorucci|

## Contributing

Please see the [contributing guide](/CONTRIBUTING.md) for guidelines on how to best contribute to this project.

## License

[Apache License, Version 2.0](/LICENSE)

&copy; [F5, Inc.](https://www.f5.com/) 2025
