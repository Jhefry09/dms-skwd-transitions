# Feature: dms-skwd-transitions
Branch: main | Strategy: ask-on-risk
Runner: /usr/lib64/qt6/bin/qsb & python3 onnxruntime

## Specs
- S1: "un pluguin que me permita activar las transiciones del skwd... transiciones normales"
- S2: "recrearlas y agregarlas al menu de dms o tengo que usar de fondo @skwd-wall si o si ? por que tener toda la app corriendo cuando solo quiero las trancisiones me parece exagerado" -> Shaders GLSL nativos compilados con qsb a .frag.qsb para ShaderEffect en Quickshell.
- S3: "hacer tambien el pluguin para controlar las animaciones de mejor manera" -> Manifiesto plugin.json, daemon SkwdTransitions.qml y UI SkwdTransitionsSettings.qml con controles de duración, easing y parámetros.
- S4: "agregarle el soporte para procesar las imagenes para la parte de dibujado que necesita una ia para compilar la imagen" -> Pipeline de dibujo con shader de revelado progresivo wp_drawing.frag y fallback procedural instantáneo.
- S5: "usar nuestro propio interprete para la generacion de los mapas de trasos y demas cosas? y asi evitar depender de skwd para ello, quiero que el pluguin funcione de manera autonoma y asi evitar depender de otro proyecto" -> Script scripts/draw_extractor.py autónomo con onnxruntime y Pillow, sin binarios externos de skwd.

## Tasks
- [x] T1 (S1, S2): Portar y compilar shader wp_slat_turn.frag a .qsb con qsb | Route: inline | Commit: ready
- [x] T2 (S1, S2): Portar y compilar shaders wp_sunlit_arcade.frag y wp_glitch.frag a .qsb | Route: inline | Commit: ready
- [x] T3 (S4, S5): Desarrollar interprete de trazos scripts/draw_extractor.py con onnxruntime | Route: inline | Commit: ready
- [x] T4 (S4, S5): Desarrollar shader wp_drawing.frag con modo IA y fallback procedural, y compilar a .qsb | Route: inline | Commit: ready
- [x] T5 (S1, S3): Crear manifiesto plugin.json y daemon coordinador SkwdTransitions.qml | Route: inline | Commit: ready
- [x] T6 (S3): Implementar panel de configuración SkwdTransitionsSettings.qml en DMS | Route: inline | Commit: ready
- [x] T7 (S1, S3, S5): Enlazar a ~/.config/dms/plugins/ y verificar en vivo en Wayland/DMS | Route: inline | Commit: ready
- [x] T8 (S1, S3): Corregir renderizado en FBO SceneGraph de QtQuick y precarga asíncrona en SkwdTransitions.qml | Route: inline | Commit: ready

## Log
- L1 (2026-11-07): "ahora vamos a continuar con el desarrollo del pluguin de @IDEAPROYECTS/dms-skwd-transitions/PROYECTO.md ,ahorita estamos con el gestor de dms activo y lo que quiero terminar de lograr es un pluguin que me permita activar las transiciones del skwd, hay que empezar con la planeacion, ahi clone el repo para que puedas investigarlo lo que necesito por el momento es solo las transiciones normales no esa que esta hecha con ia y luego ya lo hacemos ese, primero genera un plan"
- L2 (2026-11-07): "aun no continuemos con el plan primero hay que ver que tecnologias usar, si es que ya hay una predefinida para los pluguins que usa dms a demas de implementar lo que es sdd para la implementacion de funciones, etc. asi que primero dime que tecnologias vamos a usar"
- L3 (2026-11-07): "pasemos a la definicion de especificaciones"
- L4 (2026-11-07): "estaba pensando en que si solo son transiciones, no hay forma de recrearlas y agregarlas al menu de dms o tengo que usar de fondo @skwd-wall si o si ? por que tener toda la app corriendo cuando solo quiero las trancisiones me parece exagerado"
- L5 (2026-11-07): "quiero tomar el camino 1 y hacer tambien el pluguin para controlar las animaciones de mejor manera y de paso agregarle el soporte para procesar las imagenes para la parte de dibujado que necesita una ia para compilar la imagen, asi que tendriamos que generar el plan de nuevo"
- L6 (2026-11-07): "con respecto a la fase 2, podriamos usar nuestro propio interprete para la generacion de los mapas de trasos y demas cosas? y asi evitar depender de skwd para ello, quiero que el pluguin funcione de manera autonoma y asi evitar depender de otro proyecto"
- L7 (2026-11-07): "vamos a guardar el plan con las reglas de negocio, no te olvides de guardar en obsidian lo que hablamos"
- L8 (2026-11-07): "provemos la opcion 1"
