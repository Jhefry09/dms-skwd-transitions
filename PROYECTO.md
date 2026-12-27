# DMS Plugin: Skwd Transitions & Native Drawing (Autonomous Edition)

> **Nota histórica:** Esta es la especificación arquitectónica inicial (v0.1). El script Python `scripts/draw_extractor.py` mencionado abajo fue reemplazado por el CLI en Rust/ONNX `tools/dms-draw-prep/` y eliminado en el PR #1. Para la documentación actual, consulta [`README.md`](README.md).

Plugin nativo para **DankMaterialShell (DMS)** que recrea y ejecuta las transiciones visuales avanzadas de shaders y el modo de **dibujo progresivo con tinta/IA** de forma 100% autónoma, sin depender de procesos o aplicaciones externas de fondo como `skwd-wall` o `skwd-walld`.

---

## 1. Motivación y Visión

### El Problema
* Las transiciones nativas de DMS están limitadas a un conjunto estático básico.
* Suites completas como `skwd-wall` ofrecen transiciones cinemáticas (shaders) y modo de dibujo por IA, pero requieren levantar binarios adicionales en segundo plano, lo que resulta redundante y pesado para usuarios que solo buscan el efecto visual.

### La Solución
Crear un **plugin 100% autónomo y desacoplado** para DMS:
1. **Shaders Nativos en DMS**: Portar los algoritmos de transición (`slat-turn`, `sunlit-arcade`, `glitch`, etc.) a fragment shaders GLSL (`.frag`) y compilarlos con `qsb` a `.frag.qsb` para que corran dentro de `ShaderEffect` de Quickshell/QtQuick.
2. **Intérprete de Inferencia Propio**: Script ligero en Python (`scripts/draw_extractor.py`) utilizando `onnxruntime` nativo del sistema para procesar el modelo de extracción de líneas (`lineart.onnx`) de forma asíncrona.
3. **Modo Dual de Dibujado**:
   - **IA Lineart**: Si el mapa de trazos ya fue extraído por el modelo neuronal.
   - **Procedural Fallback**: Si aún no se procesó, el shader ejecuta detección de bordes en tiempo real en GPU (Sobel/DoG) sin tiempo de espera.
4. **Panel de Control Avanzado**: Interfaz gráfica en los Ajustes de DMS (`SkwdTransitionsSettings.qml`) para ajustar duración, curvas de aceleración (easing) y parámetros de cada shader.

---

## 2. Arquitectura del Sistema

```text
 ┌────────────────────────────────────────────────────────┐
 │             DankMaterialShell (Quickshell)             │
 │                                                        │
 │   Selector de Fondos / Carrusel / Atajos de Teclado    │
 └──────────────────────────┬─────────────────────────────┘
                            │ (onWallpaperPathChanged /
                            │  onMonitorWallpapersChanged)
                            ▼
 ┌────────────────────────────────────────────────────────┐
 │            Plugin: dms-skwd-transitions                │
 │                                                        │
 │  • SkwdTransitions.qml (Daemon / Coordinator)          │
 │  • SkwdTransitionsSettings.qml (Panel de Ajustes M3)   │
 └─────────────┬────────────────────────────┬─────────────┘
               │                            │
   (Si requiere IA / Dibujo)                │ (Transición en pantalla)
               ▼                            ▼
 ┌───────────────────────────┐  ┌─────────────────────────┐
 │ scripts/draw_extractor.py │  │ QML ShaderEffect        │
 │ (Python + onnxruntime)    │  │ (wp_slat_turn.frag.qsb  │
 │                           │  │  wp_drawing.frag.qsb)   │
 └─────────────┬─────────────┘  └─────────────────────────┘
               │ (Cache PNG)                ▲
               └────────────────────────────┘
```

---

## 3. Especificación Formal (SDD - Spec-Driven Development)

### 3.1 Contrato de Manifiesto (`plugin.json`)
* **`id`**: `"dmsSkwdTransitions"`
* **`name`**: `"DMS Skwd Transitions"`
* **`type`**: `"daemon"`
* **`component`**: `"./SkwdTransitions.qml"`
* **`settings`**: `"./SkwdTransitionsSettings.qml"`
* **`permissions`**: `["settings_read", "settings_write"]`
* **`requires_dms`**: `">=2.0.0"`

### 3.2 Contrato de Ajustes (`Settings Schema`)

| Clave | Tipo | Default | Descripción |
| :--- | :--- | :--- | :--- |
| `enabled` | `bool` | `true` | Activa o desactiva el motor de transiciones del plugin |
| `effect` | `string` | `"slat-turn"` | Shader activo: `slat-turn`, `sunlit-arcade`, `glitch`, `drawing`, `fade` |
| `durationMs` | `int` | `1500` | Duración de la animación en milisegundos (500 - 5000) |
| `easing` | `string` | `"InOutCubic"` | Curva de animación (`InOutCubic`, `OutQuad`, `Linear`, etc.) |
| `autoProcessAI` | `bool` | `false` | Disparar extracción de líneas con IA al detectar nuevo fondo |
| `inkColor` | `string` | `"#000000"` | Color de tinta para el modo de revelado por dibujo |

### 3.3 Reglas de Negocio
1. **Prioridad No Bloqueante**: El cambio de fondo nunca debe congelar la interfaz del shell. La inferencia de IA siempre se ejecuta en un proceso secundario asíncrono.
2. **Debounce de Selección**: Si el usuario navega rápidamente entre fondos en el carrusel, se aplica un debounce de 150 ms para no saturar la GPU ni lanzar múltiples procesos de inferencia simultáneos.
3. **Caché Determinista**: Los mapas de trazos se guardan en `~/.cache/dms-transitions/<SHA256>/lineart.png`. Si la caché existe para la imagen, no se vuelve a ejecutar la inferencia.
4. **Respeto Multimonitor**: El plugin debe gestionar transiciones independientes por monitor cuando `SessionData.perMonitorWallpaper` esté activo.

---

## 4. Estructura de Archivos del Proyecto

```text
dms-skwd-transitions/
├── plugin.json                       # Metadatos del plugin DMS
├── SkwdTransitions.qml                # Daemon coordinador de eventos
├── SkwdTransitionsSettings.qml        # UI de configuración integrada en DMS
├── scripts/
│   └── draw_extractor.py             # Intérprete autónomo Python + onnxruntime
├── shaders/
│   ├── frag/
│   │   ├── wp_slat_turn.frag         # Fragment shader GLSL (persianas rotativas)
│   │   ├── wp_sunlit_arcade.frag     # Fragment shader GLSL (rayos volumétricos)
│   │   ├── wp_glitch.frag            # Fragment shader GLSL (desplazamiento digital)
│   │   └── wp_drawing.frag           # Fragment shader GLSL (revelado por trazos de tinta)
│   └── qsb/                          # Binarios compilados listos para Qt/Quickshell
├── models/                           # Enlaces o modelos ONNX autónomos
└── PROYECTO.md                       # Especificación de arquitectura y diseño
```

---

## 5. Fases de Implementación

1. **Fase 1: Portabilidad de Shaders GLSL a QSB** (`slat-turn`, `sunlit-arcade`, `glitch`).
2. **Fase 2: Intérprete Autónomo de Líneas IA** (`scripts/draw_extractor.py` con `onnxruntime`).
3. **Fase 3: Shader de Revelado por Dibujo** (`wp_drawing.frag`).
4. **Fase 4: Integración del Daemon y UI de Ajustes en DMS** (`SkwdTransitions.qml` y `SkwdTransitionsSettings.qml`).
5. **Fase 5: Pruebas y Despliegue en Vivo**.
