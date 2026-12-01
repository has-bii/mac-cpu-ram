@MainActor
final class TopAppsSampling {
    typealias Sample = (uptime: UInt64, processes: (footprints: [ProcessFootprint], cpuTimes: [ProcessCPUTime])?)
    typealias Rankings = (cpu: [AppCPUUsage]?, ram: [AppFootprint])

    private let collect: @Sendable () async -> Sample
    private let publish: (Rankings) -> Void
    private var generation = 0
    private var sampler: AppCPUSampler?
    private var pending: Task<Void, Never>?

    init(collect: @escaping @Sendable () async -> Sample, publish: @escaping (Rankings) -> Void) {
        self.collect = collect
        self.publish = publish
    }

    func start() {
        stop()
        sampler = AppCPUSampler()
    }

    func stop() {
        generation += 1
        pending?.cancel()
        pending = nil
        sampler = nil
    }

    @discardableResult
    func refresh(apps: @escaping @MainActor @Sendable () -> [RunningApp]) -> Task<Void, Never>? {
        guard pending == nil, let sampler else { return nil }
        let generation = generation
        let task = Task.detached(priority: .utility) { [weak self, collect] in
            let sample = await collect()
            guard let apps = await self?.snapshotApps(apps, generation: generation), !Task.isCancelled else {
                await self?.finish(nil, generation: generation)
                return
            }
            var sampler = sampler
            let cpu = sampler.sample(sample.processes?.cpuTimes, at: sample.uptime, apps: apps)
            let ram = RAMMonitor.topApps(processes: sample.processes?.footprints ?? [], apps: apps)
            await self?.finish((sampler, (cpu, ram)), generation: generation)
        }
        pending = task
        return task
    }

    private func snapshotApps(_ apps: @MainActor () -> [RunningApp], generation: Int) -> [RunningApp]? {
        guard generation == self.generation, !Task.isCancelled else { return nil }
        return apps()
    }

    private func finish(_ result: (sampler: AppCPUSampler, rankings: Rankings)?, generation: Int) {
        // A late completion must not clear the new session's pending task or install its baseline.
        guard generation == self.generation else { return }
        pending = nil
        guard let result, !Task.isCancelled else { return }
        sampler = result.sampler
        publish(result.rankings)
    }
}
