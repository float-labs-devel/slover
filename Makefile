# Slover GNU/Linux (fork do Clover, base Slackware Current)
# Atalhos para validar, construir, empacotar e publicar.
#   make build           Desktop (KDE Plasma 6)  -> slover-amd64.iso
#   make build-lite      Lite (Xfce)             -> slover-lite-amd64.iso
#   make build-server    Server (sem desktop)    -> slover-server-amd64.iso
#   make build-netinstall Netinstall (mínimo)    -> slover-netinstall-amd64.iso
#   make build-all       todas as edições em sequência

SHELL       := /bin/bash
WORK_DIR    ?= /tmp/slover-build
DIST_DIR    ?= dist
MAX_ISO_MB  ?= 1900
ISO_NAME    ?= slover-amd64.iso
ISO_FILE    := $(DIST_DIR)/$(ISO_NAME)

.PHONY: all build build-lite build-server build-netinstall build-all _build-edition \
        clean check-size verify check check-release smoke-iso repo help

all: build

## build: valida o repositório e constrói a ISO Desktop (KDE, Slackware Current)
build: verify
	@$(MAKE) --no-print-directory _build-edition SLOVER_EDITION=desktop \
		ISO_NAME=slover-amd64.iso MAX_ISO_MB=1900

## build-lite: valida o repositório e constrói a ISO Lite (Xfce)
build-lite: verify
	@$(MAKE) --no-print-directory _build-edition SLOVER_EDITION=lite \
		ISO_NAME=slover-lite-amd64.iso MAX_ISO_MB=1900

## build-server: valida o repositório e constrói a ISO Server
build-server: verify
	@$(MAKE) --no-print-directory _build-edition SLOVER_EDITION=server \
		ISO_NAME=slover-server-amd64.iso MAX_ISO_MB=1900

## build-netinstall: valida o repositório e constrói a ISO Netinstall
build-netinstall: verify
	@$(MAKE) --no-print-directory _build-edition SLOVER_EDITION=netinstall \
		ISO_NAME=slover-netinstall-amd64.iso MAX_ISO_MB=1024

## build-all: constrói todas as ISOs
build-all: build-lite build-server build-netinstall build
	@echo "[slover] Todas as ISOs foram construídas em $(DIST_DIR)."

_build-edition:
	sudo env SLOVER_EDITION=$(SLOVER_EDITION) SLOVER_ISO_NAME=$(ISO_NAME) \
		SLOVER_WORK=$(WORK_DIR) SLOVER_DIST=$(abspath $(DIST_DIR)) \
		SLOVER_MAX_ISO_MB=$(MAX_ISO_MB) bash scripts/build.sh
	@$(MAKE) --no-print-directory check-size ISO_NAME=$(ISO_NAME) MAX_ISO_MB=$(MAX_ISO_MB)

## verify: lint, pacotes .txz, políticas Slackware/slapt-get e build do repositório
verify:
	bash scripts/verify-repo.sh --no-iso

## check-release: confere versões e consistência antes de lançar (somente leitura)
check-release:
	bash scripts/check-release.sh

## shellcheck: alias de verify (lint estático)
shellcheck: verify

## check: validação estática (bash/sh -n, python compile, shellcheck, JSON)
check:
	bash scripts/check.sh

## lint: alias de check
lint: check

## compile-po: compile po/pt_BR.po into .mo
compile-po:
	python3 scripts/compile-po.sh
## check-size: verifica limite de $(MAX_ISO_MB) MB e o SHA256SUMS
check-size:
	@if [ ! -f "$(ISO_FILE)" ]; then \
		echo "[slover] Nenhuma ISO encontrada em $(ISO_FILE)"; exit 1; \
	fi; \
	SIZE=$$(stat -c %s "$(ISO_FILE)"); \
	MAXBYTES=$$(( $(MAX_ISO_MB) * 1000000 )); \
	GB=$$(awk "BEGIN{printf \"%.2f\", $$SIZE/1000000000}"); \
	printf "[slover] ISO: %s\n[slover] Tamanho: %s bytes (%s GB)\n" "$(ISO_FILE)" "$$SIZE" "$$GB"; \
	if [ "$$SIZE" -gt "$$MAXBYTES" ]; then \
		echo "[slover] FALHA: a ISO passou do limite de $(MAX_ISO_MB) MB!"; exit 1; \
	fi; \
	echo "[slover] OK: dentro do limite de $(MAX_ISO_MB) MB."; \
	if [ -f "$(DIST_DIR)/SHA256SUMS" ]; then \
		( cd "$(DIST_DIR)" && sha256sum -c SHA256SUMS ); \
	else \
		echo "[slover] AVISO: $(DIST_DIR)/SHA256SUMS não encontrado."; \
	fi

## smoke-iso: boota a ISO em QEMU e espera o marcador de boot (SLOVER_BOOT_OK)
smoke-iso:
	bash scripts/smoke-iso.sh "$(ISO_FILE)"

## repo: gera o repositório Slackware/slapt-get local em repo-out/ (opcional: GPG_KEY=...)
repo: verify
	bash scripts/build-repo.sh --out repo-out $(if $(GPG_KEY),--gpg-key $(GPG_KEY),)

## clean: remove temporários, chroots montados, ISOs e artefatos do repositório
clean:
	@if [ "$$(id -u)" -eq 0 ]; then \
		for w in /tmp/slover-build /tmp/slover-build-lite /tmp/slover-build-server /tmp/slover-build-netinstall; do \
			for d in $$w/chroot/dev/pts $$w/chroot/dev $$w/chroot/proc $$w/chroot/sys $$w/chroot/run; do \
				mountpoint -q "$$d" && umount "$$d" || true; \
			done; \
			rm -rf $$w; \
		done; \
	else \
		sudo bash -c 'for w in /tmp/slover-build /tmp/slover-build-lite /tmp/slover-build-server /tmp/slover-build-netinstall; do for d in $$w/chroot/dev/pts $$w/chroot/dev $$w/chroot/proc $$w/chroot/sys $$w/chroot/run; do mountpoint -q "$$d" && umount "$$d" || true; done; rm -rf $$w; done'; \
	fi
	rm -rf $(DIST_DIR)/*.iso $(DIST_DIR)/SHA256SUMS $(DIST_DIR)/*.manifest repo-out public upstream-pool
	@echo "[slover] Limpeza concluída."

## help: mostra os alvos disponíveis
help:
	@echo "Slover GNU/Linux (base Slackware Current) - alvos disponíveis:"
	@grep -E '^## ' $(MAKEFILE_LIST) | sed 's/^## /  make /'
