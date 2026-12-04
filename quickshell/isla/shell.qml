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
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    margins { top: 40; left: 300 }
    implicitWidth: 640
    implicitHeight: 420
    color: "transparent"
    mask: Region { item: pill }

    // ── el tema de Omarchy ────────────────────────────────────────────────
    property color bg: "#161a20"
    property color accent: "#cbb693"
    property color fg: "#c2c7cf"
    FileView {
        path: Quickshell.env("HOME") + "/.config/omarchy/current/theme/colors.toml"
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
    property var snap: ({ view: { pet: "idle", title: "", detail: "", ask: false, count: 0 }, sessions: [], pinned: false })
    property bool online: false
    Socket {
        id: sock
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/elyares-ui.sock"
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
        property string pending: ""
        property int step: 0
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/elyares.sock"
        onConnectedChanged: {
            if (connected && pending !== "") {
                write(JSON.stringify(step ? { control: pending, step: step } : { control: pending }) + "\n"); flush(); pending = ""
                closeCmd.start()
            }
        }
    }
    Timer { id: closeCmd; interval: 300; onTriggered: cmd.connected = false }
    function send(order, step) { cmd.pending = order; cmd.step = step === undefined ? 0 : step; cmd.connected = true }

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
    readonly property bool asking: !!snap.view.ask
    readonly property bool shown: open || asking          // un permiso la abre solo
    Timer { id: openT; interval: 120; onTriggered: win.open = true }
    Timer { id: closeT; interval: 400; onTriggered: win.open = false }

    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.horizontalCenterOffset: 0
        width: win.shown ? 560 : 260
        height: win.asking ? 118 : win.open ? Math.min(420, 56 + 80 * Math.max(1, snap.sessions.length)) : 40
        radius: 26
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, 0.5)
        border.width: win.view.ask ? 2 : 1
        border.color: win.view.ask ? "#ff4d5e" : Qt.rgba(1, 1, 1, 0.16)
        clip: true

        Behavior on width { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }
        Behavior on height { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }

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
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton                 // solo la rueda: los clics siguen siendo de los botones
            onWheel: wheel => {
                const now = Date.now()
                if (snap.sessions.length < 2 || now - pill.lastWheel < 250 || !wheel.angleDelta.y) return
                pill.lastWheel = now
                win.send("tab", wheel.angleDelta.y < 0 ? 1 : -1)
            }
        }
        // El clic del medio fija o suelta la isla, como en la de Python.
        TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: win.send("pin") }

        HoverHandler {
            onHoveredChanged: { if (hovered) { closeT.stop(); openT.start() } else { openT.stop(); closeT.start() } }
        }

        // la cabecera: un punto con el color del gesto, el título y el contexto de la sesión
        Rectangle {
            id: dot
            x: 14; y: 11; width: 18; height: 18; radius: 9
            color: win.asking ? "#ff4d5e" : win.best ? win.stateColor(win.best.state) : win.accent
            Behavior on color { ColorAnimation { duration: 250 } }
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
            color: Qt.rgba(1, 1, 1, 0.12)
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
                    width: 96; height: 28; radius: 14; color: Qt.rgba(1, 1, 1, 0.10)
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

        // abierta: una fila por sesión, con su equipo
        Column {
            x: 16; y: 52
            width: pill.width - 32
            spacing: 6
            visible: !win.asking
            opacity: win.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 220 } }
            Repeater {
                model: snap.sessions
                delegate: Column {
                    width: parent.width; spacing: 4
                    opacity: index === win.bestIndex ? 1 : 0.5
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Text {
                        text: (index === win.bestIndex ? "▸ " : "   ") + modelData.proj + "  ·  " + modelData.state + (modelData.context >= 1 ? "  ·  " + Math.round(modelData.context) + "%" : "")
                        color: win.fg; font.pixelSize: 13
                    }
                    Flow {
                        width: parent.width; spacing: 6
                        Repeater {
                            model: modelData.team
                            delegate: Rectangle {
                                width: 70; height: 20; radius: 10
                                color: modelData.busy ? Qt.rgba(0.2, 0.82, 0.5, 0.25) : Qt.rgba(1, 1, 1, 0.06)
                                Text { anchors.centerIn: parent; text: modelData.role; color: win.fg; font.pixelSize: 11; opacity: modelData.busy ? 1 : 0.55 }
                            }
                        }
                    }
                }
            }
        }
    }
}
