// La isla en QML (v4): lee el estado que publica el daemon de Python en `elyares-ui.sock` y lo dibuja.
// Se corre con `qs -p quickshell/isla`. Es solo de lectura: no manda órdenes todavía.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: win

    WlrLayershell.namespace: "elyares"          // el desenfoque de Hyprland ya conoce este nombre
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: win.shown && win.panel === "chat" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None   // solo escribe cuando el chat está a la vista
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    // ── dónde va: lo decide el daemon (`elyares-ctl move`, Alt+arrastrar, el monitor enfocado) ──────────
    readonly property var place: snap.place ? snap.place : ({})
    readonly property real pos: place.pos !== undefined ? place.pos : 50           // 0 izquierda … 100 derecha
    readonly property real screenW: win.screen ? win.screen.width : 1920
    readonly property real room: Math.max(0, screenW - implicitWidth)
    // Arrastrar: la ventana real NO se mueve mientras dura (si se moviera, las coordenadas del ratón, que son de la
    // ventana, cambiarían bajo el cursor y la isla temblaría). Se dibuja un fantasma en una capa de pantalla completa y
    // al soltar la ventana salta al sitio nuevo.
    property bool dragging: false
    property bool settling: false          // soltada, esperando a que el daemon confirme el sitio nuevo
    property real dragLeft: 0
    property real dragTop: 0
    onPlaceChanged: settling = false
    Timer { id: settleT; interval: 900; onTriggered: win.settling = false }
    readonly property real baseTop: 40                                              // bajo Waybar
    margins {
        top: win.settling ? win.dragTop : win.baseTop + (win.place.y || 0)
        left: win.settling ? win.dragLeft : Math.round(win.room * win.pos / 100)
    }
    visible: !win.place.off                                                          // `elyares-ctl hide`
    // El monitor enfocado (o el de la isla fijada): solo se cambia de pantalla cuando se sabe cuál es.
    readonly property var targetScreen: {
        for (const s of Quickshell.screens) if (s.name === win.place.monitor) return s
        return null
    }
    Binding { target: win; property: "screen"; value: win.targetScreen; when: win.targetScreen !== null }
    implicitWidth: 640
    implicitHeight: win.shown || pill.height > 60 ? (win.shown && win.panel === "chat" ? 660 : 480) : 48     // cerrada, la capa es una tira: menos que pintar en cada cuadro de la animación
    color: "transparent"
    mask: Region { item: pill }

    PanelWindow {
        id: ghost
        visible: win.dragging
        screen: win.screen
        WlrLayershell.namespace: "elyares-ghost"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true; right: true; bottom: true }
        color: "transparent"
        mask: Region {}                                  // no recibe el ratón: solo se ve
        Rectangle {
            x: win.dragLeft + (win.implicitWidth - pill.width) / 2
            y: win.dragTop
            width: pill.width; height: pill.height; radius: 26
            color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.18)
            border.width: 2; border.color: win.accent
        }
    }

    // ── el tema de Omarchy ────────────────────────────────────────────────
    property color bg: "#161a20"
    property color accent: "#cbb693"
    property color fg: "#c2c7cf"
    readonly property bool light: 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b > 0.55
    FileView {
        path: Quickshell.env("ELYARES_COLORS") || Quickshell.env("HOME") + "/.config/omarchy/current/theme/colors.toml"   // la variable es para pruebas
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const pick = (key, fallback) => {
                const m = new RegExp("^" + key + "\\s*=\\s*\"(#[0-9a-fA-F]{6})\"", "m").exec(text())
                return m ? m[1] : fallback
            }
            win.bg = pick("background", "#161a20"); win.accent = pick("accent", "#cbb693"); win.fg = pick("foreground", "#c2c7cf")
        }
    }

    // ── el estado de la isla, del daemon ──────────────────────────────────
    property var snap: ({ view: { pet: "idle", title: "", detail: "", ask: false, count: 0 }, sessions: [], pinned: false, panels: ({}) })
    property bool online: false
    Socket {
        id: sock
        path: Quickshell.env("ELYARES_UI_SOCK") || Quickshell.env("XDG_RUNTIME_DIR") + "/elyares-ui.sock"   // la variable es para pruebas
        connected: true
        parser: SplitParser {
            onRead: data => { try { win.snap = JSON.parse(data) } catch (e) {} }
        }
        onConnectedChanged: win.online = connected
    }
    Timer {                                      // si el daemon se reinicia, vuelve a conectarse
        interval: 2000; repeat: true; running: !sock.connected
        onTriggered: sock.connected = true
    }

    // ── órdenes al daemon: por `elyares.sock`, que ya comprueba de quién vienen ──────────────
    // «Permitir» no se acepta si la orden viene de dentro de una sesión de Claude: eso lo decide el daemon.
    Socket {
        id: cmd
        property var pending: null
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/elyares.sock"
        onConnectedChanged: {
            if (connected && pending) {
                write(JSON.stringify(pending) + "\n"); flush(); pending = null
                closeCmd.start()
            }
        }
    }
    Timer { id: closeCmd; interval: 300; onTriggered: cmd.connected = false }
    // `extra`: campos de la orden además de `control` (por ejemplo `{ action: "next" }` para Spotify)
    function moreName() {                                // el nombre del panel de «Más» a la vista, para la pestaña
        var names = { flows: "Flujos", projects: "Proyectos", git: "Git", usage: "Consumo", spotify: "Spotify", containers: "Docker", servers: "SSH" }
        return names[win.panel] ? names[win.panel] + " ›" : ""
    }
    function send(order, step, extra) {
        const msg = { control: order }
        if (step) msg.step = step
        if (extra) for (const k in extra) msg[k] = extra[k]
        cmd.pending = msg; cmd.connected = true
    }

    // Los colores de aviso no son del tema.
    function petColor(p) {
        return p === "permission" ? "#ff4d5e" : p === "working" ? "#35d07f" : p === "done" ? "#35d07f"
             : p === "annoyed" ? "#ff4d5e" : p === "waiting" ? "#ffd23f" : win.accent
    }
    function stateColor(st) {
        return st === "permission" || st === "alert" ? "#ff4d5e" : st === "working" || st === "done" ? "#35d07f"
             : st === "waiting" ? "#ffd23f" : win.accent
    }
    readonly property var view: snap.view
    // La sesión que se ve: la que el usuario eligió (rueda o teclado) o, si no hay, la más urgente.
    readonly property int bestIndex: {
        for (let i = 0; i < snap.sessions.length; i++) if (snap.sessions[i].sid === snap.tab) return i
        return 0
    }
    // La sesión que pide permiso (puede no ser la que se ve).
    readonly property var asker: {
        for (let i = 0; i < snap.sessions.length; i++) if (snap.sessions[i].asking) return snap.sessions[i]
        return null
    }
    readonly property var best: {
        for (let i = 0; i < snap.sessions.length; i++) if (snap.sessions[i].sid === snap.tab) return snap.sessions[i]
        return snap.sessions.length ? snap.sessions[0] : null
    }

    // ── abrir con pausa del ratón ─────────────────────────────────────────
    property bool open: false
    onOpenChanged: win.send("panel", 0, { name: open ? panel : "" })       // el daemon solo lee el panel que se ve
    onPanelChanged: if (open) win.send("panel", 0, { name: panel })
    property bool showRest: false                     // «En reposo» entero, o solo las 3 últimas
    readonly property int restCount: { let n = 0; for (let i = 0; i < snap.sessions.length; i++) if (snap.sessions[i].group === "rest") n++; return n }
    property string openSid: ""                       // la sesión con su detalle abierto en Sesiones
    property string panel: Quickshell.env("ELYARES_PANEL") || "sesiones"           // sesiones | pomodoro | spotify | usage | git
    readonly property bool asking: !!snap.view.ask
    readonly property bool shown: open || asking || !!snap.pinned || !!win.place.expanded   // un permiso la abre solo; `elyares-ctl open` y fijar también
    Timer { id: openT; interval: 120; onTriggered: win.open = true }
    Timer { id: closeT; interval: 400; onTriggered: if (!chatView.typing || win.panel !== "chat") win.open = false }

    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.horizontalCenterOffset: 0
        width: win.shown ? (win.shown && win.panel === "chat" ? 600 : 560) : win.place.compact ? 190 : 260
        opacity: win.dragging ? 0.35 : 1
        height: win.asking ? 118 : win.shown ? win.panel === "chat" ? 620 : win.panel === "projects" ? 460 : panel !== "sesiones" ? 232 : Math.min(460, 78 + 12 + Math.max(40, rows.height)) : 40
        radius: 26
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, win.light ? 0.93 : 0.5)   // un tema claro no puede ser vidrio: el texto oscuro no se lee
        border.width: win.view.ask ? 2 : 1
        border.color: win.view.ask ? "#ff4d5e" : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.16)
        clip: true

        Behavior on width { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }
        Behavior on height { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }

        // El color del agente que se ve, como un velo que sube desde abajo (como el de las tarjetas de la isla de GTK).
        Rectangle {
            id: wash
            anchors.fill: parent; radius: pill.radius
            property color tone: win.asking ? "#ff4d5e" : win.best && win.best.accent ? win.best.accent : win.accent
            Behavior on tone { ColorAnimation { duration: 300 } }
            visible: win.shown || win.asking
            gradient: Gradient {
                GradientStop { position: 0.35; color: Qt.rgba(wash.tone.r, wash.tone.g, wash.tone.b, 0) }
                GradientStop { position: 1.0; color: Qt.rgba(wash.tone.r, wash.tone.g, wash.tone.b, win.light ? 0.16 : 0.20) }
            }
        }

        SequentialAnimation {                          // la sacudida de un permiso nuevo
            id: shake
            NumberAnimation { target: pill; property: "anchors.horizontalCenterOffset"; to: 5; duration: 45 }
            NumberAnimation { target: pill; property: "anchors.horizontalCenterOffset"; to: -5; duration: 80 }
            NumberAnimation { target: pill; property: "anchors.horizontalCenterOffset"; to: 4; duration: 80 }
            NumberAnimation { target: pill; property: "anchors.horizontalCenterOffset"; to: -3; duration: 80 }
            NumberAnimation { target: pill; property: "anchors.horizontalCenterOffset"; to: 0; duration: 60 }
        }
        Connections { target: win; function onAskingChanged() { if (win.asking) shake.restart() } }

        // La rueda cambia de sesión (abajo la siguiente, arriba la anterior), un cambio cada 250 ms.
        property double lastWheel: 0
        WheelHandler {                                   // un manejador, no un MouseArea: recibe la rueda aunque no haya foco
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const now = Date.now()
                if (win.panel === "chat" || snap.sessions.length < 2 || now - pill.lastWheel < 250 || !event.angleDelta.y) return   // en el chat la rueda es del scroll
                pill.lastWheel = now
                win.send("tab", event.angleDelta.y < 0 ? 1 : -1)
            }
        }
        // Alt + arrastrar (con el botón del medio o el izquierdo) mueve la isla por toda la pantalla (como en la de GTK); al soltar se guarda en el daemon.
        DragHandler {
            id: mover
            target: null
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            acceptedModifiers: Qt.AltModifier
            // Le gana a lo que haya debajo (el texto seleccionable del chat, los botones): Alt + arrastrar siempre es mover.
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real startLeft: 0
            property real startTop: 0
            onActiveChanged: {
                if (active) {
                    startLeft = win.margins.left; startTop = win.margins.top
                    win.dragLeft = startLeft; win.dragTop = startTop
                    win.dragging = true
                } else if (win.dragging) {
                    const where = win.room > 0 ? Math.round(win.dragLeft * 1000 / win.room) / 10 : 50
                    win.send("move", 0, { where: where, y: Math.round(win.dragTop - win.baseTop) })
                    win.settling = true; settleT.restart()
                    win.dragging = false
                }
            }
            // La ventana no se mueve mientras dura (se dibuja un fantasma), así que las coordenadas de la escena son estables.
            onCentroidChanged: {
                if (!active) return
                const dx = centroid.scenePosition.x - centroid.scenePressPosition.x
                const dy = centroid.scenePosition.y - centroid.scenePressPosition.y
                win.dragLeft = Math.max(0, Math.min(win.room, startLeft + dx))
                win.dragTop = Math.max(win.baseTop, Math.min((win.screen ? win.screen.height : 1080) - 48, startTop + dy))
            }
        }
        // El clic del medio fija o suelta la isla, como en la de Python.
        TapHandler { acceptedButtons: Qt.MiddleButton; acceptedModifiers: Qt.NoModifier; onTapped: win.send("pin") }

        HoverHandler {
            onHoveredChanged: { if (hovered) { closeT.stop(); openT.start() } else { openT.stop(); closeT.start() } }
        }

        // la cabecera: un punto con el color del gesto, el título y el contexto de la sesión
        Mascot {
            x: 12; y: 5
            sprites: snap.panels && snap.panels.sprites ? snap.panels.sprites : ""
            pet: win.view.pet
            role: win.best && win.best.role ? win.best.role : "engineer"
            body: win.best && win.best.accent ? win.best.accent : win.accent
            ink: win.bg
            signal: win.petColor(win.view.pet)
        }
        Text {
            x: 44; y: 7
            width: pill.width - 60 - (snap.sessions.length > 1 ? 52 : 0)
            elide: Text.ElideRight
            color: win.fg
            font.pixelSize: 14
            text: !win.online ? "sin conexión con elyares-engineer"
                : win.asking ? (win.asker ? win.asker.proj : "") + "  ·  pide permiso"
                : win.best ? win.best.proj + "  ·  " + (win.best.tool ? win.best.tool : win.best.state)
                : "sin sesiones"
        }
        Rectangle {                                  // «2/3»: qué sesión se ve de cuántas
            visible: snap.sessions.length > 1
            anchors.right: parent.right; anchors.rightMargin: 12; y: 8
            width: counter.width + 14; height: 22; radius: 11
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)
            Text { id: counter; anchors.centerIn: parent; color: win.fg; font.pixelSize: 12; font.bold: true
                   text: (win.bestIndex + 1) + "/" + snap.sessions.length }
            // Clic izquierdo: la sesión que sigue. Clic derecho: la anterior.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => win.send("tab", mouse.button === Qt.RightButton ? -1 : 1)
            }
        }
        Rectangle {                                  // la raya de contexto
            visible: win.best && win.best.context >= 1
            x: 16; y: 34; height: 2; radius: 1
            width: (pill.width - 32) * Math.min(100, win.best ? win.best.context : 0) / 100
            color: !win.best ? "transparent" : win.best.context >= 90 ? "#ff4d5e" : win.best.context >= 70 ? "#ff9f43" : win.best.context >= 50 ? "#ffd23f" : "#35d07f"
            Behavior on width { SpringAnimation { spring: 3; damping: 0.9; epsilon: 0.5 } }
        }

        // un permiso: qué pide y los dos botones
        Item {
            visible: win.asking
            x: 16; y: 48; width: pill.width - 32; height: 60
            Text {
                width: parent.width; elide: Text.ElideRight; color: win.fg; font.pixelSize: 13
                text: win.asker ? (win.asker.ask_tool ? win.asker.ask_tool + ": " : "") + win.asker.tool : ""
            }
            Row {
                anchors.right: parent.right; y: 26; spacing: 8
                Rectangle {
                    width: 96; height: 28; radius: 14; color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.10)
                    Text { anchors.centerIn: parent; text: "Denegar"; color: win.fg; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; onClicked: win.send("deny") }
                }
                Rectangle {
                    width: 96; height: 28; radius: 14; color: win.accent
                    Text { anchors.centerIn: parent; text: "Permitir"; color: win.bg; font.pixelSize: 13; font.bold: true }
                    MouseArea { anchors.fill: parent; onClicked: win.send("allow") }
                }
            }
        }

        // abierta: una tarjeta por sesión, con su equipo
        Row {                                            // las pestañas: lo de todos los días; el resto, en «Más»
            x: 16; y: 46; spacing: 4
            visible: win.shown && !win.asking
            Repeater {
                model: [{ k: "sesiones", t: "Sesiones" }, { k: "chat", t: "Chat" }, { k: "pomodoro", t: "Pomodoro" }, { k: "more", t: "Más ›" }]
                delegate: Rectangle {
                    readonly property bool on: win.panel === modelData.k || (modelData.k === "more" && ["sesiones", "chat", "pomodoro"].indexOf(win.panel) < 0)
                    width: tabLabel.width + 14; height: 24; radius: 12
                    color: on ? win.accent : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08)
                    Text { id: tabLabel; anchors.centerIn: parent; font.pixelSize: 12; color: parent.on ? win.bg : win.fg
                           text: modelData.k === "more" ? (win.moreName() || modelData.t) : modelData.t }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.panel = modelData.k }
                }
            }
        }
        PanelView {
            x: 16; y: 84; width: pill.width - 32; height: 140
            visible: win.shown && !win.asking && win.panel !== "sesiones" && win.panel !== "chat" && win.panel !== "flows" && win.panel !== "projects" && win.panel !== "more"
            which: win.panel; info: snap.panels ? snap.panels : ({}); fg: win.fg; accent: win.accent
            onSpotifyAction: action => win.send("spotify", 0, { action: action })
            onServerOpen: alias => win.send("server", 0, { alias: alias })
        }
        MoreView {
            x: 16; y: 84; width: pill.width - 32; height: 140
            visible: win.shown && !win.asking && win.panel === "more"
            fg: win.fg; accent: win.accent
            onPick: key => win.panel = key
        }
        ProjectsView {
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "projects"
            groups: snap.panels && snap.panels.projects ? snap.panels.projects : []
            fg: win.fg; accent: win.accent
            onPick: key => { win.send("say_project", 0, { text: key }); win.panel = "chat" }
        }
        ChatView {
            id: chatView
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "chat"
            chat: snap.panels && snap.panels.chat ? snap.panels.chat : ({})
            fg: win.fg; accent: win.accent; bg: win.bg
            sprites: snap.panels && snap.panels.sprites ? snap.panels.sprites : ""
            agent: snap.panels && snap.panels.chat && snap.panels.chat.accent ? snap.panels.chat.accent : (win.best && win.best.accent ? win.best.accent : win.accent)
            onChoose: (what, value) => win.send("say_" + what, 0, { text: value })
            onSend: text => win.send("say", 0, { text: text })
            onAttach: path => win.send("say_attach", 0, { text: path })
            onPaste: win.send("say_paste")
            onWord: w => win.send("say_word", 0, { text: w })
            onStop: win.send("say_stop")
        }
        FlowsView {
            x: 16; y: 84; width: pill.width - 32; height: 140
            visible: win.shown && !win.asking && win.panel === "flows"
            flows: snap.panels && snap.panels.flows ? snap.panels.flows : ({})
            fg: win.fg; accent: win.accent; bg: win.bg
            onRun: name => win.send("flow_run", 0, { name: name })
            onStop: win.send("flow_stop")
        }
        // ── Sesiones: agrupadas por urgencia (esperan algo de ti · trabajando · en reposo) ──
        // Las filas que actúan miden 52 px; las quietas, 28. El daemon ya las manda en ese orden: aquí solo se
        // pintan los encabezados cuando cambia el grupo.
        Flickable {
            id: list
            x: 16; y: 78; width: pill.width - 32; height: pill.height - 78 - 12
            visible: !win.asking && win.panel === "sesiones"
            opacity: win.shown ? 1 : 0
            clip: true; contentWidth: width; contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            Behavior on opacity { NumberAnimation { duration: 220 } }
            readonly property var titles: ({ wait: "Esperan algo de ti", work: "Trabajando", rest: "En reposo" })
            function glyph(m) {                      // la forma dice el estado aunque no se vea el color
                return m.state === "permission" ? "▲" : m.state === "waiting" ? "◐" : m.state === "done" ? "✔"
                     : m.state === "working" ? "●" : m.state === "alert" ? (m.reply ? "✔" : m.tone === "ok" ? "✔" : m.tone === "info" ? "ℹ" : "✖") : "○"
            }
            function tone(m) {                       // «terminó» de un agente va con su color, no en rojo como un permiso
                return m.state === "alert" && m.reply ? (m.accent ? m.accent : win.accent) : win.stateColor(m.state)
            }
            function ago(s) { return s < 60 ? Math.round(s) + " s" : s < 3600 ? Math.round(s / 60) + " min" : Math.floor(s / 3600) + " h " + Math.round((s % 3600) / 60) + " min" }
            function twin(m) {                       // dos sesiones del mismo proyecto y rama: se distinguen por su id
                let n = 0
                for (let i = 0; i < snap.sessions.length; i++) if (snap.sessions[i].proj === m.proj && snap.sessions[i].branch === m.branch) n++
                return n > 1
            }
            Column {
                id: rows
                width: list.width
                spacing: 4
                Text {                               // nada que mostrar: conectando, o de verdad sin sesiones
                    visible: !snap.sessions.length
                    width: parent.width; topPadding: 20; horizontalAlignment: Text.AlignHCenter
                    color: win.fg; opacity: 0.6; font.pixelSize: 13
                    text: win.online ? "Sin sesiones activas" : "Conectando con elyares-engineer…"
                }
                Repeater {
                    model: snap.sessions
                    delegate: Column {
                        id: item
                        width: rows.width
                        spacing: 4
                        readonly property var prev: index > 0 ? snap.sessions[index - 1] : null
                        readonly property bool head: !prev || prev.group !== modelData.group
                        readonly property int restIdx: { let n = 0; for (let i = 0; i < index; i++) if (snap.sessions[i].group === "rest") n++; return n }
                        // En reposo caben 3: las demás son sesiones viejas de la misma carpeta y se abren con «Ver más»
                        visible: modelData.group !== "rest" || restIdx < 3 || win.showRest || win.openSid === modelData.sid || index === win.bestIndex
                        readonly property bool active: modelData.group !== "rest"
                        Text {
                            visible: item.head
                            topPadding: index > 0 ? 8 : 0; leftPadding: 4
                            color: win.fg; opacity: 0.55; font.pixelSize: 11; font.bold: true; font.letterSpacing: 0.6
                            text: (list.titles[modelData.group] || "Sesiones").toUpperCase()
                        }
                        Rectangle {
                            id: card
                            readonly property bool current: index === win.bestIndex
                            readonly property color accent: modelData.accent ? modelData.accent : win.accent
                            width: parent.width; height: item.active ? 52 : 28; radius: item.active ? 12 : 8
                            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, current ? 0.11 : item.active ? 0.06 : 0.03)
                            border.width: 1
                            border.color: current ? Qt.rgba(accent.r, accent.g, accent.b, 0.7) : "transparent"
                            Behavior on color { ColorAnimation { duration: 160 } }
                            Rectangle {              // el velo del personaje, solo si espera o trabaja
                                anchors.fill: parent; radius: parent.radius
                                visible: item.active
                                gradient: Gradient {
                                    GradientStop { position: 0.4; color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0) }
                                    GradientStop { position: 1.0; color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, modelData.group === "wait" ? 0.30 : 0.16) }
                                }
                            }
                            Rectangle { x: 0; y: 8; width: 3; height: parent.height - 16; radius: 1.5; color: card.accent }
                            Text {                   // el estado: forma y color
                                x: 12; y: item.active ? 8 : 5; width: 18; horizontalAlignment: Text.AlignHCenter
                                color: list.tone(modelData); font.pixelSize: 14
                                text: list.glyph(modelData)
                            }
                            Text {                   // proyecto · rama (y el id si hay dos iguales)
                                x: 36; y: item.active ? 7 : 5; width: parent.width - 36 - right.width - 14
                                elide: Text.ElideRight; color: win.fg; font.pixelSize: item.active ? 14 : 12
                                textFormat: Text.StyledText
                                text: "<b>" + modelData.proj + "</b>" + (modelData.branch ? "  <font color='" + Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.6) + "'>⎇ " + modelData.branch + "</font>" : "")
                                      + (list.twin(modelData) ? "  <font color='" + Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.5) + "'>#" + modelData.sid.slice(0, 4) + "</font>" : "")
                            }
                            Row {                    // a la derecha: cuánto lleva así y lo lleno que va el contexto
                                id: right
                                anchors.right: parent.right; anchors.rightMargin: 12; y: item.active ? 8 : 6
                                spacing: 8
                                Text { color: win.fg; opacity: 0.6; font.pixelSize: 12; visible: modelData.state_s >= 5; text: list.ago(modelData.state_s) }
                                Text {
                                    visible: modelData.context >= 1
                                    color: modelData.context >= 90 ? "#ff4d5e" : modelData.context >= 70 ? "#ff9f43" : win.fg
                                    opacity: modelData.context >= 70 ? 1 : 0.6; font.pixelSize: 12
                                    text: Math.round(modelData.context) + " %"
                                }
                            }
                            Text {                   // lo que hace ahora (o lo que pide)
                                visible: item.active
                                x: 36; y: 29; width: parent.width - 48 - team.width
                                elide: Text.ElideRight; color: win.fg; opacity: 0.7; font.pixelSize: 12
                                text: modelData.asking ? "Pide permiso" + (modelData.ask_tool ? " · " + modelData.ask_tool : "")
                                                       + (modelData.blocked ? " · de " + modelData.blocked : "")
                                    : (modelData.tool ? modelData.tool + (modelData.detail ? " · " : "") : "") + modelData.detail
                            }
                            Row {                    // los subagentes que trabajan ahora
                                id: team
                                visible: item.active
                                anchors.right: parent.right; anchors.rightMargin: 12; y: 30
                                spacing: 4
                                Repeater {
                                    model: modelData.team
                                    delegate: Rectangle {
                                        visible: modelData.busy && modelData.role !== "engineer"
                                        width: visible ? tl.width + 14 : 0; height: 16; radius: 8
                                        readonly property color tone: modelData.accent ? modelData.accent : win.accent
                                        color: Qt.rgba(tone.r, tone.g, tone.b, 0.30)
                                        Text { id: tl; x: 7; anchors.verticalCenter: parent.verticalCenter; color: win.fg; font.pixelSize: 10; text: modelData.role }
                                    }
                                }
                            }
                            MouseArea {              // clic: ver esa sesión y abrir o cerrar su detalle
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.reply && modelData.actions && modelData.actions.length && modelData.actions[0].chat) {   // «ver respuesta»: directo al chat
                                        win.send("act", 0, { sid: modelData.sid, key: 0 }); win.panel = "chat"
                                    } else {
                                        win.openSid = win.openSid === modelData.sid ? "" : modelData.sid; win.send("tab", modelData.sid)
                                    }
                                }
                            }
                        }
                        // El detalle de la abierta: lo que hace (trabajando), lo que hizo (acabó, en orden) o los botones
                        // de lo que espera (permiso: Permitir/Denegar o ir a su chat; aviso: sus botones).
                        Rectangle {
                            id: detail
                            readonly property var m: modelData
                            readonly property var steps: modelData.steps || []
                            readonly property bool shown: win.openSid === modelData.sid
                            visible: shown
                            width: parent.width; height: shown ? detailCol.implicitHeight + 24 : 0; radius: 12
                            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.07)
                            border.width: 1; border.color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.35)
                            component Btn: Rectangle {
                                property string label: ""
                                property bool primary: false
                                signal tapped()
                                height: 26; width: bl.width + 24; radius: 13
                                color: primary ? win.accent : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)
                                Text { id: bl; anchors.centerIn: parent; font.pixelSize: 12; font.bold: parent.primary; color: parent.primary ? win.bg : win.fg; text: parent.label }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
                            }
                            Column {
                                id: detailCol
                                x: 14; y: 12; width: parent.width - 28; spacing: 8
                                Text {               // dónde: carpeta y rama
                                    width: parent.width; elide: Text.ElideMiddle; color: win.fg; opacity: 0.6; font.pixelSize: 11
                                    visible: !!detail.m.cwd
                                    text: detail.m.cwd + (detail.m.branch ? "  ·  ⎇ " + detail.m.branch : "")
                                }
                                // permiso
                                Column {
                                    visible: !!detail.m.asking; width: parent.width; spacing: 8
                                    Text { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight; color: win.fg; font.pixelSize: 13
                                           text: (detail.m.ask_tool ? detail.m.ask_tool + ": " : "") + detail.m.tool + (detail.m.blocked ? "   (lo pide " + detail.m.blocked + ")" : "") }
                                    Row {
                                        spacing: 8
                                        Btn { label: "Denegar"; onTapped: win.send("deny", 0, { sid: detail.m.sid }) }
                                        Btn { label: "Permitir"; primary: true; onTapped: win.send("allow", 0, { sid: detail.m.sid }) }
                                        Btn { label: "Ir al chat"; onTapped: { win.send("tab", detail.m.sid); win.panel = "chat" } }
                                    }
                                }
                                // aviso con ficha (una alerta): su detalle y sus botones
                                Column {
                                    visible: !detail.m.asking && !!detail.m.card; width: parent.width; spacing: 6
                                    Text { visible: !!detail.m.where; width: parent.width; elide: Text.ElideRight; color: win.fg; font.pixelSize: 12; font.bold: true
                                           text: detail.m.where + (detail.m.note ? "   " + detail.m.note : "") }
                                    Repeater {
                                        model: detail.m.lines
                                        delegate: Text { width: detailCol.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; color: win.fg; opacity: 0.8; font.pixelSize: 12; text: modelData }
                                    }
                                    Row {
                                        spacing: 8
                                        Btn { label: "Descartar"; onTapped: win.send("act", 0, { sid: detail.m.sid, key: "dismiss" }) }
                                        Repeater {
                                            model: detail.m.actions
                                            delegate: Btn { label: modelData.label; primary: index === 0
                                                            onTapped: { win.send("act", 0, { sid: detail.m.sid, key: index }); if (modelData.chat) { win.openSid = ""; win.panel = "chat" } } }
                                        }
                                    }
                                }
                                // la línea de tiempo: lo que hizo, del más viejo al más nuevo; el último es «ahora» si trabaja
                                Column {
                                    visible: !detail.m.asking && !detail.m.card; width: parent.width; spacing: 0
                                    Text { color: win.fg; opacity: 0.55; font.pixelSize: 11; font.bold: true; bottomPadding: 6
                                           text: detail.m.group === "work" ? "AHORA" : detail.m.state === "done" ? "LO QUE HIZO" : "LO ÚLTIMO" }
                                    Text { visible: !detail.steps.length; color: win.fg; opacity: 0.55; font.pixelSize: 12; text: "Sin pasos registrados todavía" }
                                    Repeater {
                                        model: detail.steps
                                        delegate: Item {
                                            readonly property bool last: index === detail.steps.length - 1
                                            width: detailCol.width; height: Math.max(22, stepText.implicitHeight + 6)
                                            Rectangle { x: 4; y: index === 0 ? 10 : 0; width: 1; height: parent.height - (index === 0 ? 10 : 0) - (last ? parent.height - 10 : 0)
                                                        color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.25) }
                                            Rectangle { x: 0; y: 6; width: 9; height: 9; radius: 4.5
                                                        color: last && detail.m.group === "work" ? win.stateColor("working") : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, last ? 0.8 : 0.35) }
                                            Text { id: stepText; x: 20; y: 3; width: parent.width - 20 - 64; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                                                   color: win.fg; opacity: last ? 1 : 0.7; font.pixelSize: 12; text: modelData.text }
                                            Text { anchors.right: parent.right; y: 4; color: win.fg; opacity: 0.5; font.pixelSize: 11
                                                   text: modelData.ago_s < 5 ? "ahora" : "hace " + list.ago(modelData.ago_s) }
                                        }
                                    }
                                    Row {            // los subagentes que trabajan ahora
                                        topPadding: 8; spacing: 4
                                        visible: detail.m.group === "work"
                                        Repeater {
                                            model: detail.m.team
                                            delegate: Rectangle {
                                                visible: modelData.busy && modelData.role !== "engineer"
                                                width: visible ? sl.width + 14 : 0; height: 18; radius: 9
                                                readonly property color tone: modelData.accent ? modelData.accent : win.accent
                                                color: Qt.rgba(tone.r, tone.g, tone.b, 0.30)
                                                Text { id: sl; x: 7; anchors.verticalCenter: parent.verticalCenter; color: win.fg; font.pixelSize: 10; text: modelData.role + (modelData.detail ? " · " + modelData.detail : "") }
                                            }
                                        }
                                    }
                                }
                                Btn { visible: !detail.m.asking && !detail.m.card; label: "Ir al chat"; onTapped: { win.send("tab", detail.m.sid); win.panel = "chat" } }
                            }
                        }
                    }
                }
                Text {                               // abrir o cerrar las que pasan de 3 en reposo
                    visible: win.restCount > 3
                    width: parent.width; topPadding: 4; horizontalAlignment: Text.AlignHCenter
                    color: win.fg; opacity: 0.6; font.pixelSize: 12
                    text: win.showRest ? "Ver menos" : "Ver " + (win.restCount - 3) + " más en reposo"
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.showRest = !win.showRest }
                }
            }
        }
    }
}
