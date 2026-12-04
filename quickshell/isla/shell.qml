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
        height: win.asking ? 118 : win.shown ? win.panel === "chat" ? 620 : win.panel === "projects" ? 460 : panel !== "sesiones" ? 232 : Math.min(420, 84 + 88 * Math.max(1, snap.sessions.length)) : 40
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
            x: 12; y: 7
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
            agent: snap.panels && snap.panels.chat && snap.panels.chat.accent ? snap.panels.chat.accent : (win.best && win.best.accent ? win.best.accent : win.accent)
            onChoose: (what, value) => win.send("say_" + what, 0, { text: value })
            onSend: text => win.send("say", 0, { text: text })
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
        Column {
            x: 16; y: 80
            width: pill.width - 32
            spacing: 8
            visible: !win.asking && win.panel === "sesiones"
            opacity: win.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 220 } }
            Repeater {
                model: snap.sessions
                delegate: Rectangle {
                    id: card
                    readonly property bool current: index === win.bestIndex
                    width: parent.width; height: 80; radius: 14
                    color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, current ? 0.10 : 0.05)
                    border.width: 1
                    border.color: current ? Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.7) : "transparent"
                    readonly property color accent: modelData.accent ? modelData.accent : win.accent
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Rectangle {                                  // el velo del personaje: sube desde abajo mientras trabaja o espera
                        anchors.fill: parent; radius: parent.radius
                        visible: modelData.state !== "idle"
                        opacity: card.current ? 1 : 0.6
                        gradient: Gradient {
                            GradientStop { position: 0.3; color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0) }
                            GradientStop { position: 1.0; color: Qt.rgba(card.accent.r, card.accent.g, card.accent.b, 0.34) }
                        }
                    }
                    Rectangle {                                  // el color del personaje y el estado
                        x: 10; y: 12; width: 4; height: 22; radius: 2; color: card.accent
                    }
                    Rectangle {
                        x: 22; y: 17; width: 12; height: 12; radius: 6
                        color: win.stateColor(modelData.state)
                    }
                    Text {
                        x: 42; y: 10; width: parent.width - 52 - ctx.width
                        elide: Text.ElideRight; color: win.fg; font.pixelSize: 14; font.bold: true
                        text: modelData.proj + "  ·  " + (modelData.tool ? modelData.tool : modelData.state)
                    }
                    Text {
                        id: ctx
                        anchors.right: parent.right; anchors.rightMargin: 12; y: 11
                        visible: modelData.context >= 1
                        color: modelData.context >= 90 ? "#ff4d5e" : modelData.context >= 70 ? "#ff9f43" : win.fg
                        font.pixelSize: 12
                        text: Math.round(modelData.context) + "%"
                    }
                    Text {
                        x: 42; y: 30; width: parent.width - 56
                        elide: Text.ElideRight; color: win.fg; opacity: 0.6; font.pixelSize: 12
                        text: modelData.detail
                    }
                    Flow {
                        x: 12; y: 52; width: parent.width - 24; spacing: 6
                        Repeater {
                            model: modelData.team
                            delegate: Rectangle {
                                visible: modelData.busy || modelData.role === "engineer"   // los quietos no caben ni importan
                                width: label.width + 16; height: 20; radius: 10
                                color: modelData.busy ? Qt.rgba(chipTone.r, chipTone.g, chipTone.b, 0.30) : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.06)
                                readonly property color chipTone: modelData.accent ? modelData.accent : win.accent
                                Rectangle {
                                    x: 6; y: 7; width: 6; height: 6; radius: 3
                                    color: modelData.accent ? modelData.accent : win.accent
                                    opacity: modelData.busy ? 1 : 0.5
                                }
                                Text {
                                    id: label
                                    x: 16; anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.role; color: win.fg; font.pixelSize: 11; opacity: modelData.busy ? 1 : 0.55
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
