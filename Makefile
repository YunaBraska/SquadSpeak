.PHONY: build test run check package

MAC = sh tests/macos-ci.sh auto build/macos-ci

build:
	$(MAC) prepare
	$(MAC) build

test: build
	$(MAC) test

run: build
	open build/macos-ci/app/squadspeak.app

check: test package

package: build
	MACOS_SIGNING_IDENTITY=- MACOS_NOTARY_PROFILE= SIGN_UPDATES=false $(MAC) package
