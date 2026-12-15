SWIFTC = xcrun swiftc -swift-version 5 -target $(shell uname -m)-apple-macos13.0 -module-cache-path .build/cache
SOURCES = $(wildcard Sources/*.swift)

.PHONY: build cli test
build cli: .build/skydive

.build/skydive: $(SOURCES) CLI/main.swift Makefile
	mkdir -p .build
	$(SWIFTC) -Osize -whole-module-optimization $(filter %.swift,$^) -o $@

test: build
	$(SWIFTC) $(SOURCES) Tests/main.swift -o .build/tests
	.build/tests
	python3 Tests/setup.py
