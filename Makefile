# SPDX-License-Identifier: MIT
SHELL := /bin/bash
.DEFAULT_GOAL := all

.PHONY: all bootstrap kernel rootfs m1n1 pongoterm receiver payload verify-payload host module check clean distclean

all:
	$(MAKE) kernel
	$(MAKE) rootfs
	$(MAKE) m1n1
	$(MAKE) pongoterm
	$(MAKE) payload
	$(MAKE) verify-payload
	$(MAKE) host

bootstrap:
	./scripts/bootstrap.sh

kernel:
	./scripts/build-kernel.sh

rootfs:
	./scripts/build-rootfs.sh

m1n1:
	./scripts/build-m1n1.sh

pongoterm:
	./scripts/build-pongoterm.sh

receiver:
	./scripts/rebuild-receiver.sh

payload:
	./scripts/build-payload.sh

verify-payload:
	./scripts/verify-payload.sh

host:
	$(MAKE) -C host

module:
	$(MAKE) -C host/linux-driver

check:
	./scripts/check.sh

clean:
	$(MAKE) -C host clean
	-$(MAKE) -C host/linux-driver clean
	rm -rf artifacts/kernel artifacts/rootfs artifacts/m1n1 artifacts/*.bin

distclean: clean
	rm -rf build src downloads
