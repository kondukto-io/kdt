# Tooling settings
GOPATH        = $(shell go env GOPATH)
GO_BIN_DIR    = bin

# Release build metadata
MODULE        = $(shell env GO111MODULE=on go list -m)
COMMIT        = $(shell git rev-parse --short HEAD)
TAG           = $(shell git describe --tags --abbrev=0)
VERSION_TAG   = $(shell echo $(TAG)| cut -d '-' -f 1)
DATE          = $(shell git log -1 --format=%cd --date=format:"%Y%m%d")
BUILD_DIR     = _release
OUT           = $(BUILD_DIR)/kdt
IMAGE_NAME    = kondukto/kondukto-cli
# FIPS is opt-in: make all FIPS_MODULE=v1.0.0
FIPS_MODULE   = off
FIPS_VERSION  = v1.0.0
PLATFORMS     := linux/amd64 linux/arm64 windows/amd64 darwin/amd64 darwin/arm64
TEMP          = $(subst /, ,$@)
OS            = $(word 1, $(TEMP))
ARCH          = $(word 2, $(TEMP))

VERSION       := $(VERSION_TAG)

export GO111MODULE=on

# Phony targets to prevent conflicts with files of the same name
.PHONY: all fips $(PLATFORMS) help docker docker-fips clean test test-fips test_coverage \
        tidy test-local integration-test integration-test-local \
        lint nilaway gofumpt vulncheck operations operations-local

.DEFAULT_GOAL := help

help: ## Show this help
	@grep -E '^[a-zA-Z_.-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-24s\033[0m %s\n", $$1, $$2}'

# --- Dependencies ---

tidy: ## Tidy and verify Go module dependencies
	@echo "Tidying dependencies..."
	@go version
	@go mod tidy
	@go mod verify

# --- Build ---

all: $(PLATFORMS) ## Cross-compile release binaries (FIPS_MODULE=v1.0.0 enables FIPS)

fips: ## Cross-compile FIPS release binaries into _release/fips/
	$(MAKE) all FIPS_MODULE=$(FIPS_VERSION) BUILD_DIR=$(BUILD_DIR)/fips

$(PLATFORMS):
	CGO_ENABLED=0 GOFIPS140=$(FIPS_MODULE) GOOS=$(OS) GOARCH=$(ARCH) go build \
			-tags prod \
			-buildmode exe \
			-ldflags '-s -w -X github.com/kondukto-io/kdt/cmd.Version=$(VERSION) -extldflags=-static' \
			-o $(OUT)-$(OS)-$(ARCH)
ifneq ($(FIPS_MODULE),off)
	@go version -m $(OUT)-$(OS)-$(ARCH) | grep -q 'GOFIPS140=$(FIPS_MODULE)' || { echo "$(OUT)-$(OS)-$(ARCH) was not built against FIPS module $(FIPS_MODULE)"; exit 1; }
	@go version -m $(OUT)-$(OS)-$(ARCH) | grep -q 'DefaultGODEBUG=.*fips140=on' || { echo "$(OUT)-$(OS)-$(ARCH) does not enable fips140 by default"; exit 1; }
endif
	$(call hash,kdt-$(OS)-$(ARCH))

docker: linux/amd64 ## Build the Docker image from the linux/amd64 release binary
	@docker build --load --platform linux/amd64 -t $(IMAGE_NAME):latest -f Dockerfile .

docker-fips: ## Build the FIPS binary and private-base image (requires Artifactory login)
	$(MAKE) linux/amd64 FIPS_MODULE=$(FIPS_VERSION) BUILD_DIR=$(BUILD_DIR)/fips
	@docker build --load --platform linux/amd64 -t $(IMAGE_NAME):fips -f Dockerfile.fips .

# --- Tests ---

test: ## Run unit tests with race detector, coverage and JSON report (CI)
	@echo "Running unit tests..."
	@CGO_ENABLED=1 go test ./... -coverprofile=coverage.out -race -count 1 -json > test-report.json
	@go tool cover -html=coverage.out -o coverage.html
	@echo "Coverage report generated at coverage.html"

test-local: ## Run unit tests with race detector and coverage (human-readable)
	@echo "Running unit tests..."
	@go test ./... -coverprofile=coverage.out -race -count 1
	@go tool cover -html=coverage.out -o coverage.html
	@echo "Coverage report generated at coverage.html"

# Keep the dedicated FIPS test target enabled independently of normal builds.
test-fips: FIPS_MODULE = $(FIPS_VERSION)
test-fips: ## Run the FIPS crypto-path tests against the FIPS 140-3 module
	@echo "Running FIPS tests..."
	@CGO_ENABLED=0 GOFIPS140=$(FIPS_MODULE) go test ./client/ -run TestFIPS -count 1 -v

integration-test: ## Run integration tests (build tag: integration) with JSON report (CI)
	@echo "Running integration tests..."
	@CGO_ENABLED=1 go test -tags integration ./... -coverprofile=integration-coverage.out -race -count 1 -json > integration-test-report.json
	@go tool cover -html=integration-coverage.out -o integration-coverage.html
	@echo "Integration coverage report generated at integration-coverage.html"

integration-test-local: ## Run integration tests (build tag: integration) human-readable
	@echo "Running integration tests..."
	@go test -tags integration ./... -coverprofile=integration-coverage.out -race -count 1
	@go tool cover -html=integration-coverage.out -o integration-coverage.html
	@echo "Integration coverage report generated at integration-coverage.html"

test_coverage: ## Run unit tests writing coverage profile (kept for CI compatibility)
	@go test ./... -coverprofile=coverage.out

# --- Static analysis ---

lint: ## Run golangci-lint v2
	@echo "Running linters v2..."
	@go install github.com/golangci/golangci-lint/v2/cmd/golangci-lint@v2.7.2
	@"$(GOPATH)/$(GO_BIN_DIR)/golangci-lint" version
	@"$(GOPATH)/$(GO_BIN_DIR)/golangci-lint" run ./... --config=.golangci.yaml

nilaway: ## Run nilaway nil-safety analysis
	@echo "Running nilaway..."
	@go install go.uber.org/nilaway/cmd/nilaway@latest
	@"$(GOPATH)/$(GO_BIN_DIR)/nilaway" -include-pkgs="github.com/kondukto-io/kdt" ./...

gofumpt: ## Format code with gofumpt
	@echo "Running gofumpt..."
	@go install mvdan.cc/gofumpt@latest
	@"$(GOPATH)/$(GO_BIN_DIR)/gofumpt" -w .

vulncheck: ## Run govulncheck vulnerability scan
	@echo "Running vulncheck..."
	@go install golang.org/x/vuln/cmd/govulncheck@latest
	@"$(GOPATH)/$(GO_BIN_DIR)/govulncheck" -show verbose ./...

# --- Aggregates ---

operations: tidy all test integration-test lint nilaway vulncheck ## Run the full CI pipeline
	@echo ""
	@echo "All operations completed!"

operations-local: tidy all test-local integration-test-local lint nilaway vulncheck ## Run the full local pipeline
	@echo ""
	@echo "All local operations completed!"

# --- Housekeeping ---

clean: ## Remove build artifacts and generated reports
	@rm -rf $(BUILD_DIR)
	@rm -f coverage.out coverage.html integration-coverage.out integration-coverage.html \
		test-report.json integration-test-report.json golangci-lint-report.xml
	@go clean

define hash
	cd $(BUILD_DIR) && sha256sum $(1) > $(1).sha256
endef
