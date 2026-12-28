class CpuCore {
  final String name;
  final double percent;

  const CpuCore({required this.name, required this.percent});
}

class ServiceStatus {
  final String name;
  final String type;
  final String state;
  final bool active;

  const ServiceStatus({
    required this.name,
    required this.type,
    required this.state,
    required this.active,
  });
}

class ProcessInfo {
  final int pid;
  final String user;
  final double cpu;
  final double mem;
  final String command;

  const ProcessInfo({
    required this.pid,
    required this.user,
    required this.cpu,
    required this.mem,
    required this.command,
  });
}

class OllamaModelInfo {
  final String name;
  final int sizeBytes;
  final String expiresAt;

  const OllamaModelInfo({
    required this.name,
    required this.sizeBytes,
    required this.expiresAt,
  });
}

class HistorySample {
  final DateTime timestamp;
  final double cpuPercent;
  final double memPercent;

  const HistorySample({
    required this.timestamp,
    required this.cpuPercent,
    required this.memPercent,
  });
}

class VpsMetrics {
  final DateTime timestamp;
  final String host;
  final String hostname;
  final String kernel;
  final int uptimeSeconds;
  final double load1;
  final double load5;
  final double load15;
  final double cpuPercent;
  final List<CpuCore> cores;
  final int memTotalBytes;
  final int memUsedBytes;
  final int memAvailableBytes;
  final double memPercent;
  final int diskTotalBytes;
  final int diskUsedBytes;
  final int diskAvailBytes;
  final int diskPercent;
  final String netIface;
  final int netRxBytes;
  final int netTxBytes;
  final int netRxRateBps;
  final int netTxRateBps;
  final bool ollamaActive;
  final List<OllamaModelInfo> loadedModels;
  final List<ServiceStatus> services;
  final List<ProcessInfo> processes;

  const VpsMetrics({
    required this.timestamp,
    required this.host,
    required this.hostname,
    required this.kernel,
    required this.uptimeSeconds,
    required this.load1,
    required this.load5,
    required this.load15,
    required this.cpuPercent,
    required this.cores,
    required this.memTotalBytes,
    required this.memUsedBytes,
    required this.memAvailableBytes,
    required this.memPercent,
    required this.diskTotalBytes,
    required this.diskUsedBytes,
    required this.diskAvailBytes,
    required this.diskPercent,
    required this.netIface,
    required this.netRxBytes,
    required this.netTxBytes,
    required this.netRxRateBps,
    required this.netTxRateBps,
    required this.ollamaActive,
    required this.loadedModels,
    required this.services,
    required this.processes,
  });

  bool get ociSafe => memPercent >= 20.0 || cpuPercent >= 20.0;
  bool get targetMet => memPercent >= 30.0 || cpuPercent >= 30.0;
}
