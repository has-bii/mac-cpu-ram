# System Usage Monitor

A macOS menu bar monitor for checking system-wide CPU and RAM usage at a glance.

## Language

**Usage Readout**:
The single compact menu bar item that shows the system-wide CPU Usage and RAM Usage percentages.

**CPU Usage**:
The share of total logical CPU time spent busy over the latest sampling interval, expressed as a whole percentage. 100% means all logical CPUs were busy for the full interval.

**RAM Capacity**:
The total amount of physical memory installed in the Mac.

**RAM Usage**:
App, wired, and compressed memory as a whole percentage of **RAM Capacity**. Reclaimable file caches and swap are excluded; RAM Usage is not Memory Pressure.

**Usage Popover**:
The panel anchored to the Usage Readout that presents detailed CPU and RAM usage in separate tabs.

**Launch at Login**:
The opt-in setting that starts Usage Monitor in the menu bar when the current user signs in to macOS, without opening the **Usage Popover**.
_Avoid_: Launch at startup

**CPU Breakdown**:
The division of total CPU time over the latest sampling interval into user, system, and idle time. User time includes lower-priority user work; user and system time together make up **CPU Usage**.

**RAM Breakdown**:
The division of system-wide RAM Usage into app, wired, and compressed memory.

**Top Apps**:
A ranking of identifiable apps by CPU or RAM usage, with attributable helper processes counted toward their owning app. Unattributed processes are excluded from the ranking, not from system-wide usage.

**Logical CPU Usage**:
The share of one logical CPU's time spent busy over the latest sampling interval, shown as a percentage.

**App CPU Usage**:
The CPU time used by an app and its attributable helpers over the latest sampling interval, expressed relative to one logical CPU. 100% means the equivalent of one fully busy logical CPU and can be exceeded.

**App CPU Share**:
The share of the Mac's total CPU capacity used by an app and its attributable helpers over the latest sampling interval. It uses the same scale as **CPU Usage**, unlike **App CPU Usage**.

**App RAM Usage**:
The combined memory footprint of an app and its attributable helpers. It estimates the app's memory cost and is not a slice of system-wide RAM Usage.
