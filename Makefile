SHELL := /bin/bash

.PHONY: install deploy help

install:
	npm install

deploy:
	./build.sh

help:
	@printf "Targets:\n"
	@printf "  make install   Install dependencies\n"
	@printf "  make deploy    Run build.sh (requires INSTANCE_IDS)\n"
	@printf "\nExample:\n"
	@printf "  INSTANCE_IDS=\"i-01,i-02\" make deploy\n"
