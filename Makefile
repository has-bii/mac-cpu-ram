APP := .build/Usage Monitor.app
MONITOR := Sources/UsageMonitor/*.swift
APP_SOURCES := $(MONITOR) Sources/MenuBar/*.swift
TEST_SOURCES := $(MONITOR) Tests/UsageMonitorTests/*.swift

.PHONY: app test typecheck editor-config
app:
	mkdir -p "$(APP)/Contents/MacOS"
	swiftc -swift-version 6 -O $(APP_SOURCES) -o "$(APP)/Contents/MacOS/UsageMonitor"
	cp Info.plist "$(APP)/Contents/Info.plist"
	codesign --force --sign - "$(APP)"

test:
	mkdir -p .build
	swiftc -swift-version 6 $(TEST_SOURCES) -o .build/ram-monitor-tests
	.build/ram-monitor-tests

typecheck:
	swiftc -swift-version 6 -typecheck $(APP_SOURCES)
	swiftc -swift-version 6 -typecheck $(TEST_SOURCES)

editor-config:
	mkdir -p .build
	python3 -c 'import json, os, subprocess, sys; sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip(); app, tests = ([os.path.abspath(file) for file in group.split()] for group in sys.argv[1:]); json.dump([dict(directory=os.getcwd(), file=file, arguments=["swiftc", "-sdk", sdk, "-swift-version", "6", "-typecheck", *sources]) for sources in (app, tests) for file in sources if sources is app or file not in app], sys.stdout, indent=2)' "$(wildcard $(APP_SOURCES))" "$(wildcard $(TEST_SOURCES))" > .build/compile_commands.json
