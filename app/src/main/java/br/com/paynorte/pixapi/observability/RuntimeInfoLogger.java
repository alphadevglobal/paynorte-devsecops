package br.com.paynorte.pixapi.observability;

import java.nio.file.Files;
import java.nio.file.Path;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/**
 * Na subida, registra com qual usuário a JVM roda e como o heap foi dimensionado
 * frente ao limite de memória do container (cgroup). É a prova, no log, de que:
 *  - o processo não roda como root;
 *  - a JVM respeita o limit do Kubernetes (MaxRAMPercentage), evitando OOMKilled.
 */
@Component
public class RuntimeInfoLogger {

    private static final Logger log = LoggerFactory.getLogger(RuntimeInfoLogger.class);
    private static final long MB = 1024 * 1024;

    @EventListener(ApplicationReadyEvent.class)
    public void logRuntime() {
        Runtime rt = Runtime.getRuntime();
        log.atInfo()
                .addKeyValue("event", "runtime.info")
                .addKeyValue("os_user", System.getProperty("user.name"))
                .addKeyValue("java_version", System.getProperty("java.version"))
                .addKeyValue("container_memory_limit_mb", cgroupMemoryLimitMb())
                .addKeyValue("jvm_max_heap_mb", rt.maxMemory() / MB)
                .addKeyValue("available_processors", rt.availableProcessors())
                .log("runtime info: user={} maxHeap={}MB containerLimit={}MB cpus={}",
                        System.getProperty("user.name"), rt.maxMemory() / MB,
                        cgroupMemoryLimitMb(), rt.availableProcessors());
    }

    private static String cgroupMemoryLimitMb() {
        for (String file : new String[] {"/sys/fs/cgroup/memory.max", "/sys/fs/cgroup/memory/memory.limit_in_bytes"}) {
            try {
                String raw = Files.readString(Path.of(file)).trim();
                if (raw.equals("max")) {
                    return "unlimited";
                }
                long bytes = Long.parseLong(raw);
                return bytes > (1L << 50) ? "unlimited" : String.valueOf(bytes / MB);
            } catch (Exception ignored) {
                // arquivo não existe fora de container
            }
        }
        return "n/a";
    }
}
