# Everyday shortcuts. The real logic lives in Scripts/build.sh and Scripts/dmg.sh;
# CI (.github/workflows/release.yml) calls those scripts directly, not through here.
# E.g.: make run | make dmg VERSION=1.2.3

.PHONY: build install run dmg test clean

build:          ## Compiles to build/Release/Mac Orbe.app
	Scripts/build.sh

install: build  ## Compiles and installs to ~/Applications
	Scripts/build.sh --install

run:            ## Compiles, installs and opens
	Scripts/build.sh --install --open

dmg: build      ## Packages Mac-Orbe.dmg
	Scripts/dmg.sh

test:           ## Runs the Claude Code usage tests
	Scripts/testar-uso.sh

clean:          ## Removes build/ and the generated dmg
	rm -rf build Mac-Orbe.dmg
