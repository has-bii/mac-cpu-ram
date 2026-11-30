APP := .build/Usage Monitor.app
MONITOR := Sources/RAMMonitor/RAMMonitor.swift
APP_SOURCES := $(MONITOR) Sources/MenuBar/main.swift
TEST_SOURCES := $(MONITOR) Tests/RAMMonitorTests/RAMMonitorTests.swift

.PHONY: app test typecheck
app:
	mkdir -p "$(APP)/Contents/MacOS"
	swiftc -swift-version 6 -O $(APP_SOURCES) -o "$(APP)/Contents/MacOS/UsageMonitor"
	cp Info.plist "$(APP)/Contents/Info.plist"

test:
	mkdir -p .build
	swiftc -swift-version 6 $(TEST_SOURCES) -o .build/ram-monitor-tests
	.build/ram-monitor-tests

typecheck:
	swiftc -swift-version 6 -typecheck $(APP_SOURCES)
	swiftc -swift-version 6 -typecheck $(TEST_SOURCES)
