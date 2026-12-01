private struct ScriptedProcessSamples {
    let requests: AsyncStream<CheckedContinuation<TopAppsSampling.Sample, Never>>
    let collect: @Sendable () async -> TopAppsSampling.Sample

    init() {
        let (requests, steps) = AsyncStream<CheckedContinuation<TopAppsSampling.Sample, Never>>.makeStream()
        self.requests = requests
        collect = { await withCheckedContinuation { steps.yield($0) } }
    }

    static let app = RunningApp(pid: 42, name: "Editor", path: "/Apps/Editor.app", isRegular: true)

    static func sample(uptime: UInt64, ticks: UInt64, bytes: UInt64) -> TopAppsSampling.Sample {
        let path = app.path + "/editor"
        return (uptime, (
            [ProcessFootprint(pid: app.pid, path: path, bytes: bytes)],
            [ProcessCPUTime(pid: app.pid, path: path, startAbstime: 1, cpuTicks: ticks)]
        ))
    }
}

@MainActor
func testDismissalCancelsTopAppsSampling() async {
    let script = ScriptedProcessSamples()
    var requests = script.requests.makeAsyncIterator()
    var published: [TopAppsSampling.Rankings] = []
    let sampling = TopAppsSampling(collect: script.collect) { published.append($0) }

    precondition(sampling.refresh(apps: [ScriptedProcessSamples.app]) == nil)
    sampling.start()
    let pending = sampling.refresh(apps: [ScriptedProcessSamples.app])!
    let request = await requests.next()!
    sampling.stop()
    precondition(pending.isCancelled, "Dismissal must cancel pending process work")
    precondition(sampling.refresh(apps: [ScriptedProcessSamples.app]) == nil)
    request.resume(returning: ScriptedProcessSamples.sample(uptime: 100, ticks: 10, bytes: 123))
    await pending.value
    precondition(published.isEmpty, "A sample that completes after dismissal must not publish")
}

@MainActor
func testReopeningStartsFreshTopAppsSampling() async {
    let script = ScriptedProcessSamples()
    var requests = script.requests.makeAsyncIterator()
    var published: [TopAppsSampling.Rankings] = []
    let apps = [ScriptedProcessSamples.app]
    let sampling = TopAppsSampling(collect: script.collect) { published.append($0) }

    sampling.start()
    let initial = sampling.refresh(apps: apps)!
    await requests.next()!.resume(returning: ScriptedProcessSamples.sample(uptime: 100, ticks: 10, bytes: 123))
    await initial.value
    precondition(published.count == 1 && published[0].cpu == nil && published[0].ram.map(\.bytes) == [123])

    let old = sampling.refresh(apps: apps)!
    let oldRequest = await requests.next()!
    sampling.stop()
    sampling.start()
    let reopened = sampling.refresh(apps: apps)!
    let reopenedRequest = await requests.next()!

    oldRequest.resume(returning: ScriptedProcessSamples.sample(uptime: 200, ticks: 60, bytes: 234))
    await old.value
    precondition(published.count == 1, "A result from the previous opening must not publish")
    precondition(sampling.refresh(apps: apps) == nil, "Old work must not free the new opening's in-flight slot")

    reopenedRequest.resume(returning: ScriptedProcessSamples.sample(uptime: 300, ticks: 160, bytes: 345))
    await reopened.value
    precondition(published.count == 2 && published[1].cpu == nil && published[1].ram.map(\.bytes) == [345],
                 "The first sample after reopening must show fresh RAM and no CPU interval")

    let next = sampling.refresh(apps: apps)!
    await requests.next()!.resume(returning: ScriptedProcessSamples.sample(uptime: 400, ticks: 210, bytes: 456))
    await next.value
    precondition(published.count == 3 && published[2].cpu?.map(\.percentage) == [50])
}

@MainActor
func testWakingStartsFreshTopAppsSampling() async {
    let script = ScriptedProcessSamples()
    var requests = script.requests.makeAsyncIterator()
    var published: [TopAppsSampling.Rankings] = []
    let apps = [ScriptedProcessSamples.app]
    let sampling = TopAppsSampling(collect: script.collect) { published.append($0) }

    sampling.start()
    let initial = sampling.refresh(apps: apps)!
    await requests.next()!.resume(returning: ScriptedProcessSamples.sample(uptime: 100, ticks: 10, bytes: 123))
    await initial.value
    let beforeSleep = sampling.refresh(apps: apps)!
    let beforeSleepRequest = await requests.next()!
    sampling.stop()
    precondition(beforeSleep.isCancelled && sampling.refresh(apps: apps) == nil,
                 "Sleep must cancel pending work and pause new sampling")

    sampling.start()
    let afterWake = sampling.refresh(apps: apps)!
    await requests.next()!.resume(returning: ScriptedProcessSamples.sample(uptime: 900, ticks: 200, bytes: 345))
    await afterWake.value
    precondition(published.count == 2 && published[1].cpu == nil && published[1].ram.map(\.bytes) == [345],
                 "Wake must start a fresh CPU interval and still show RAM immediately")

    beforeSleepRequest.resume(returning: ScriptedProcessSamples.sample(uptime: 200, ticks: 60, bytes: 234))
    await beforeSleep.value
    precondition(published.count == 2, "A pre-sleep sample must not publish after wake")

    let next = sampling.refresh(apps: apps)!
    await requests.next()!.resume(returning: ScriptedProcessSamples.sample(uptime: 1_000, ticks: 275, bytes: 456))
    await next.value
    precondition(published.count == 3 && published[2].cpu?.map(\.percentage) == [75],
                 "The next interval must use the wake baseline, not the pre-sleep sample")
}
