# Datos, tablas y gráficas reproducibles

Desde el entorno preparado con [la guía de instalación](../getting_started.md),
los objetivos del Makefile permiten repetir la campaña o reutilizar sus mediciones.

| Comando | Uso |
|---|---|
| `make thesis` | Sintetiza las cinco semillas por arquitectura, ejecuta las pruebas y los benchmarks, y exporta los artefactos en modo diagnóstico. |
| `make thesis-quick` | Repite la verificación y los benchmarks, reutilizando las réplicas guardadas. |
| `make full-campaign` | Añade la validación de CoreMark, la captura en la DE1-SoC y la comprobación estricta de la evidencia. |
| `make report` | Ejecuta las suites de cocotb y exporta los artefactos con las mediciones guardadas. |
| `make report-quick` | Exporta con los datos disponibles, sin sintetizar, simular ni acceder a la placa. |
| `make check-artifacts` | Comprueba los hashes y recalcula las métricas a partir de los CSV publicados. |

`make thesis FORCE=1` repite la síntesis, las pruebas y los benchmarks
aunque haya resultados guardados. Las capturas de placa se reanudan por
semilla. [Protocolo de captura física](coremark_physical_crc.md)

La salida predeterminada es `build/reports/latest/`. En `thesis/tables/` se
guardan las tablas listas para `\input`. En `thesis/figures/diagrams/` se
guardan las figuras PGFPlots, sus fuentes independientes y, si se activa
la compilación, sus PDF. Las tablas emplean `booktabs`, `float`, `siunitx`, `graphicx` y `xcolor`.
Las gráficas usan PGFPlots 1.18. El compilador predeterminado es `pdflatex`
si está disponible, o `pdflatex.exe` en WSL. También utiliza `standalone`
y `lmodern` para las figuras independientes.

Los CSV bajo `results/` conservan los contadores y las métricas derivadas.
`manifest.json` registra el estado, las incidencias de evidencia y los hashes
de las entradas y salidas. El texto del manuscrito se redacta por separado.

Para exportar sin instalar LaTeX, elige una carpeta separada de las mediciones.

```sh
make report-quick REPORT_FLAGS= REPORT_DIR=build/reports/mi-campaña
make check-artifacts REPORT_DIR=build/reports/mi-campaña
```

Para usar los CSV, réplicas y XML de otra ejecución, indica sus directorios al
generar y comprobar el paquete.

```sh
.venv/bin/python3 scripts/generate_reports.py \
  --results-dir /ruta/mediciones --verification-dir /ruta/cocotb \
  --output-dir build/reports/mis-datos

.venv/bin/python3 scripts/generate_reports.py --check \
  --results-dir /ruta/mediciones --verification-dir /ruta/cocotb \
  --output-dir build/reports/mis-datos
```

## Procedencia de los datos

- Los XML recientes de `verification/cocotb/` tienen prioridad sobre los
  XML archivados. Los resultados de smoke tests de CoreMark se guardan aparte
  en `results/coremark_smoke_<arch>.xml`.
- Los directorios `results/<arch>/replica_<semilla>/` aportan Fmax y recursos
  de la misma implementación. La aceleración temporal empareja las semillas
  presentes en ambas arquitecturas. El rendimiento calculado a Fmax es una
  proyección.
- `results/results_benchmarks.csv` aporta los ciclos e instrucciones retiradas.
  El generador recalcula CPI e IPC desde esos enteros. Los benchmarks fallidos
  conservan sus contadores y su estado en el paquete. El throughput y la
  aceleración usan las ejecuciones válidas.
- CoreMark usa la última captura de `results/hardware_<arch>_coremark_v2.csv`.
  Cuando falta esa captura, la fila histórica de `results/results_coremark.csv`
  se muestra con el estado de validación correspondiente.
  [Captura y validación CRC de CoreMark](coremark_physical_crc.md)
- Las tablas de caminos críticos usan los informes opcionales
  `results/timing_paths_<arch>.txt` y deben citar la implementación a la que
  corresponde cada informe.

La generación verifica las entradas, las salidas y la compilación solicitada
en un directorio temporal. Si se detecta un fallo en esa fase, se conserva el
paquete anterior. Una publicación correcta guarda la versión anterior como
`latest.previous-*` cuando se usa el destino predeterminado.

`make validate-campaign` exige evidencia completa y vigente después de las
capturas físicas. El modo diagnóstico permite exportar las mediciones
disponibles y revisar las incidencias en `manifest.json`.

## Pruebas de los generadores

```sh
make frequency-test
.venv/bin/python3 -m unittest verification.test_campaign_integrity verification.test_campaign_order
```
