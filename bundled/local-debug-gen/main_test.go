package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestBuildRewriteOverlay_RewritesPortalOrgBackendEndpoint(t *testing.T) {
	serviceRoot := writeLocalYAMLFixture(t, "portal")
	allocations := map[string]portAssignment{
		"portal": {GRPC: 17000, HTTP: 18000},
		"org":    {GRPC: 17001, HTTP: 18001},
	}
	selectedSet := map[string]bool{"portal": true, "org": true}

	overlay, err := buildRewriteOverlay(serviceRoot, "portal", allocations, selectedSet)
	if err != nil {
		t.Fatalf("buildRewriteOverlay returned error: %v", err)
	}

	org, ok := asMap(overlay["org"])
	if !ok {
		t.Fatalf("overlay missing org section: %#v", overlay)
	}

	if got := org["backend_endpoint"]; got != "http://127.0.0.1:18001" {
		t.Fatalf("unexpected org.backend_endpoint: got %#v", got)
	}

	app, ok := asMap(overlay["app"])
	if !ok {
		t.Fatalf("overlay missing app section: %#v", overlay)
	}
	if got := app["port"]; got != 18000 {
		t.Fatalf("unexpected app.port: got %#v", got)
	}
	grpc, _ := asMap(app["middleware"])
	grpc, _ = asMap(grpc["grpc"])
	client, _ := asMap(grpc["client"])
	orgClient, _ := asMap(client["org"])
	if got := orgClient["addr"]; got != "127.0.0.1:17001" {
		t.Fatalf("unexpected grpc client org addr: got %#v", got)
	}
}

func TestBuildRewriteOverlay_SkipsPortalOrgBackendEndpointWhenOrgNotSelected(t *testing.T) {
	serviceRoot := writeLocalYAMLFixture(t, "portal")
	allocations := map[string]portAssignment{
		"portal": {GRPC: 17000, HTTP: 18000},
	}
	selectedSet := map[string]bool{"portal": true}

	overlay, err := buildRewriteOverlay(serviceRoot, "portal", allocations, selectedSet)
	if err != nil {
		t.Fatalf("buildRewriteOverlay returned error: %v", err)
	}

	if _, ok := overlay["org"]; ok {
		t.Fatalf("overlay unexpectedly contains org section: %#v", overlay["org"])
	}
}

func writeLocalYAMLFixture(t *testing.T, serviceName string) string {
	t.Helper()
	serviceRoot := filepath.Join(t.TempDir(), serviceName)
	configDir := filepath.Join(serviceRoot, "config")
	if err := os.MkdirAll(configDir, 0o755); err != nil {
		t.Fatalf("mkdir config dir: %v", err)
	}

	content := []byte(`app:
  port: 8080
  middleware:
    grpc:
      server:
        default:
          addr: :9000
      client:
        default:
          addr: 127.0.0.1:9000
        org:
          addr: 10.0.18.13:31104
`)

	if err := os.WriteFile(filepath.Join(configDir, "local.yml"), content, 0o644); err != nil {
		t.Fatalf("write local.yml: %v", err)
	}

	return serviceRoot
}
