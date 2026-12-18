SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

MODULES := $(patsubst %/,%,$(sort $(dir $(wildcard modules/*/main.tf))))
ENVS    := envs/dev envs/prod
DIRS    := $(MODULES) $(ENVS)

.PHONY: help init fmt fmt-check validate test tflint checkov docs docs-check scripts zizmor lint all clean

help: ## Show targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-12s %s\n", $$1, $$2}'

init: ## terraform init (no backend) in every module and env
	@for d in $(DIRS); do \
	  echo "==> init $$d"; \
	  terraform -chdir=$$d init -backend=false -input=false -no-color > /dev/null; \
	done

fmt: ## Rewrite all .tf/.tfvars/.tftest.hcl files to canonical format
	terraform fmt -recursive

fmt-check: ## Fail if anything is not formatted
	terraform fmt -check -recursive -diff

validate: init ## terraform validate everywhere
	@for d in $(DIRS); do \
	  echo "==> validate $$d"; \
	  terraform -chdir=$$d validate -no-color; \
	done

test: init ## terraform test (mocked provider, no Azure credentials needed)
	@for d in $(DIRS); do \
	  echo "==> test $$d"; \
	  terraform -chdir=$$d test -no-color; \
	done

tflint: ## tflint with the terraform and azurerm rulesets
	tflint --init --config "$(CURDIR)/.tflint.hcl"
	tflint --recursive --config "$(CURDIR)/.tflint.hcl" --format compact

checkov: ## Static security scan (inline skips must carry a reason)
	checkov --config-file .checkov.yaml

docs: ## Regenerate the inputs/outputs section of every module README
	@for d in $(MODULES); do terraform-docs --config .terraform-docs.yml "$$d"; done

docs-check: docs ## Fail if a module README is out of date
	git diff --exit-code -- 'modules/*/README.md'

scripts: ## shellcheck + tests for scripts/ (needs shellcheck, jq)
	shellcheck scripts/*.sh tests/scripts/*.sh
	bash tests/scripts/run.sh

zizmor: ## Audit the GitHub Actions workflows
	zizmor --offline --persona=regular .github/workflows

lint: fmt-check validate tflint checkov docs-check zizmor ## Everything CI runs except tests

all: lint test scripts ## Everything CI runs

clean: ## Remove local .terraform directories
	find . -type d -name .terraform -prune -exec rm -rf {} +
