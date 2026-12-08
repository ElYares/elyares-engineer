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
            width: pill.width; height: pill.height; radius: win.sq(26)
            color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.18)
            border.width: 2; border.color: win.accent
        }
    }

    // ── el tema de Omarchy ────────────────────────────────────────────────
    // «Omarchy» sigue al sistema (colors.toml); cualquier otro tema trae sus colores en el snapshot (`panels.theme`).
    property color fileBg: "#161a20"
    property color fileAccent: "#cbb693"
    property color fileFg: "#c2c7cf"
    readonly property var th: snap.panels && snap.panels.theme ? snap.panels.theme : ({})
    readonly property bool themed: !!th.bg && th.name !== "omarchy"
    readonly property bool tech: !!(snap.place && snap.place.tech)   // «Modo técnico» (el mismo `tech_style` de la v2)
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    readonly property bool season: th.name === "navidad"             // el adorno de temporada (focos y guirnalda)
    readonly property color bg: themed ? th.bg : fileBg
    readonly property color accent: themed ? th.accent : fileAccent
    readonly property color fg: themed ? th.fg : fileFg
    readonly property bool light: 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b > 0.55
    // Los colores de aviso no son del tema, pero sobre un fondo claro van en su paso oscuro para que se lean
    // (los mismos de `themes.SIGNALS`, que una prueba revisa a 4.5:1).
    readonly property color cOk: light ? "#166534" : "#35d07f"
    readonly property color cErr: light ? "#991b1b" : "#ff4d5e"
    readonly property color cWarn: light ? "#7a4f00" : "#ffd23f"
    readonly property color cHot: light ? "#9a3412" : "#ff9f43"
    function ink(c) { return light ? Qt.darker(c, 1.9) : c }          // el color de un personaje, como texto sobre el fondo
    FileView {
        path: Quickshell.env("ELYARES_COLORS") || Quickshell.env("HOME") + "/.config/omarchy/current/theme/colors.toml"   // la variable es para pruebas
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const pick = (key, fallback) => {
                const m = new RegExp("^" + key + "\\s*=\\s*\"(#[0-9a-fA-F]{6})\"", "m").exec(text())
                return m ? m[1] : fallback
            }
            win.fileBg = pick("background", "#161a20"); win.fileAccent = pick("accent", "#cbb693"); win.fileFg = pick("foreground", "#c2c7cf")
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
        property var queue: []                    // varias órdenes seguidas no se pisan: una por conexión (el daemon lee un mensaje por vez)
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/elyares.sock"
        onConnectedChanged: {
            if (connected && queue.length) { write(JSON.stringify(queue.shift()) + "\n"); flush(); closeCmd.restart() }
            else if (!connected && queue.length) reopen.start()      // quedan órdenes: otra conexión para la siguiente
        }
    }
    Timer { id: closeCmd; interval: 150; onTriggered: cmd.connected = false }
    Timer { id: reopen; interval: 30; onTriggered: cmd.connected = true }
    // `extra`: campos de la orden además de `control` (por ejemplo `{ action: "next" }` para Spotify)
    function moreName() {                                // el nombre del panel de «Más» a la vista, para la pestaña
        var names = { projects: "Proyectos", pomodoro: "Pomodoro", usage: "Consumo", spotify: "Spotify", containers: "Docker", servers: "SSH", themes: "Temas" }
        return names[win.panel] ? names[win.panel] + " ›" : ""
    }
    function send(order, step, extra) {
        const msg = { control: order }
        if (step) msg.step = step
        if (extra) for (const k in extra) msg[k] = extra[k]
        cmd.queue.push(msg)
        if (!cmd.connected && !reopen.running) cmd.connected = true
    }

    // Los colores de aviso no son del tema.
    function petColor(p) {
        return p === "permission" ? win.cErr : p === "working" ? win.cOk : p === "done" ? win.cOk
             : p === "annoyed" ? win.cErr : p === "waiting" ? win.cWarn : win.accent
    }
    function signalColor(sig, fallback) {          // el color de lo que pasó: bien, mal o espera una respuesta tuya
        return sig === "ok" ? win.cOk : sig === "err" ? win.cErr : sig === "ask" ? win.cWarn : fallback
    }
    function stateColor(st) {
        return st === "permission" || st === "alert" ? win.cErr : st === "working" || st === "done" ? win.cOk
             : st === "waiting" ? win.cWarn : win.accent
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
    // «Rama nueva…» y «Editar en el chat» del panel Git: el daemon pide abrir el chat con un texto ya escrito.
    readonly property var gitChat: snap.panels && snap.panels.git && snap.panels.git.chat ? snap.panels.git.chat : null
    property int gitChatSeen: -1
    onGitChatChanged: if (gitChat && gitChat.seq !== gitChatSeen) { gitChatSeen = gitChat.seq; win.panel = "chat"; prefillT.restart() }
    Timer { id: prefillT; interval: 200; onTriggered: if (win.gitChat) chatView.prefill(win.gitChat.text) }
    property bool showRest: false                     // «En reposo» entero, o solo las 3 últimas
    // Las sesiones agrupadas por proyecto, en el orden de urgencia en que el daemon las manda: la primera de cada
    // proyecto es la que lo representa (`lead`) y de ella salen su color, su estado y su línea.
    readonly property var projects: {
        const by = {}, out = []
        for (const s of snap.sessions) {
            let p = by[s.proj]
            if (!p) { p = by[s.proj] = { proj: s.proj, sessions: [], branch: "", group: s.group, lead: s }; out.push(p) }
            p.sessions.push(s)
            if (!p.branch && s.branch) p.branch = s.branch
        }
        return out
    }
    readonly property int restCount: { let n = 0; for (let i = 0; i < projects.length; i++) if (projects[i].group === "rest") n++; return n }
    property string openProj: ""                      // el proyecto cuya pantalla está abierta en Sesiones ('' = la lista)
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
        height: win.asking ? 118 : win.shown ? win.panel === "chat" ? 620 : win.panel === "projects" ? 460 : win.panel === "themes" ? 400 : win.panel === "git" ? 420 : panel !== "sesiones" ? 232 : Math.min(460, 78 + 12 + Math.max(40, rows.height)) : 40
        radius: win.sq(26)
        color: Qt.rgba(win.bg.r, win.bg.g, win.bg.b, win.light ? 0.93 : 0.5)   // un tema claro no puede ser vidrio: el texto oscuro no se lee
        border.width: win.view.ask ? 2 : 1
        border.color: win.view.ask ? win.cErr : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.16)
        clip: true

        Behavior on width { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }
        Behavior on height { SpringAnimation { spring: win.shown ? 4.2 : 7; damping: win.shown ? 0.26 : 1.0; epsilon: 0.25 } }

        // Navidad, como en la v2: una tira de focos de colores por el borde que parpadean (uno de cada tres apagado, y va
        // corriendo) y una guirnalda roja, verde y dorada bajo la cabecera. Solo existe con ese tema y con la isla abierta.
        Canvas {
            id: lights
            anchors.fill: parent; z: 5
            visible: win.season && win.shown && !win.asking
            property int phase: 0
            readonly property var bulbs: ["#e83b3b", "#2eb86b", "#f5c542", "#4d99ff"]
            Timer { interval: 450; repeat: true; running: lights.visible; onTriggered: { lights.phase++; lights.requestPaint() } }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height, i = 6, r = 20, step = 30, PI = Math.PI
                if (w < 140 || h < 100) return
                const x0 = i, y0 = i, x1 = w - i, y1 = h - i
                const top = x1 - x0 - 2 * r, side = y1 - y0 - 2 * r, arc = PI * r / 2
                const total = 2 * top + 2 * side + 4 * arc
                function at(s) {                                   // el punto a `s` px por el borde redondeado, en sentido horario
                    let a
                    if (s < top) return [x0 + r + s, y0]
                    s -= top
                    if (s < arc) { a = -PI / 2 + s / r; return [x1 - r + r * Math.cos(a), y0 + r + r * Math.sin(a)] }
                    s -= arc
                    if (s < side) return [x1, y0 + r + s]
                    s -= side
                    if (s < arc) { a = s / r; return [x1 - r + r * Math.cos(a), y1 - r + r * Math.sin(a)] }
                    s -= arc
                    if (s < top) return [x1 - r - s, y1]
                    s -= top
                    if (s < arc) { a = PI / 2 + s / r; return [x0 + r + r * Math.cos(a), y1 - r + r * Math.sin(a)] }
                    s -= arc
                    if (s < side) return [x0, y1 - r - s]
                    s -= side
                    a = PI + s / r
                    return [x0 + r + r * Math.cos(a), y0 + r + r * Math.sin(a)]
                }
                ctx.strokeStyle = "rgba(13, 64, 31, 0.75)"; ctx.lineWidth = 1.5      // el cable
                ctx.beginPath()
                ctx.moveTo(x0 + r, y0); ctx.lineTo(x1 - r, y0); ctx.arc(x1 - r, y0 + r, r, -PI / 2, 0)
                ctx.lineTo(x1, y1 - r); ctx.arc(x1 - r, y1 - r, r, 0, PI / 2)
                ctx.lineTo(x0 + r, y1); ctx.arc(x0 + r, y1 - r, r, PI / 2, PI)
                ctx.lineTo(x0, y0 + r); ctx.arc(x0 + r, y0 + r, r, PI, 1.5 * PI)
                ctx.stroke()
                const n = Math.round(total / step)
                for (let k = 0; k < n; k++) {
                    const p = at(k * total / n), c = Qt.color(bulbs[k % bulbs.length])
                    const lit = (k + phase) % 3 !== 0                                // un foco de cada tres, apagado
                    if (lit) {
                        ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.22); ctx.beginPath(); ctx.arc(p[0], p[1], 10, 0, 2 * PI); ctx.fill()
                    }
                    ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, lit ? 1 : 0.35); ctx.beginPath(); ctx.arc(p[0], p[1], 4, 0, 2 * PI); ctx.fill()
                }
                const gy = 40                                                         // la guirnalda: rojo, verde y dorado en tramos de 14 px
                const garland = ["#d63a3a", "#2f9e5b", "#f5c542"]
                for (let x = 18, g = 0; x < w - 18; x += 14, g++) {
                    ctx.fillStyle = garland[g % 3]
                    ctx.fillRect(x, gy, Math.min(14, w - 18 - x), 3)
                }
            }
        }

        // El color del agente que se ve, como un velo que sube desde abajo (como el de las tarjetas de la isla de GTK).
        Rectangle {
            id: wash
            anchors.fill: parent; radius: pill.radius
            property color tone: win.asking ? win.cErr : win.best && win.best.accent ? win.best.accent : win.accent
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
                if (win.panel === "chat" || win.panel === "themes" || win.panel === "projects" || snap.sessions.length < 2 || now - pill.lastWheel < 250 || !event.angleDelta.y) return   // en el chat la rueda es del scroll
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
        Badge {                              // quién es: su color y sus letras; el aro dice el gesto
            x: 12; y: 7; size: 26
            role: win.best && win.best.role ? win.best.role : "engineer"
            tone: win.best && win.best.accent ? win.best.accent : win.accent
            ring: win.view.pet === "idle" ? "transparent" : win.petColor(win.view.pet)
        }
        Text { font.family: win.fam;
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
            width: counter.width + 14; height: 22; radius: win.sq(11)
            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)
            Text { font.family: win.fam; id: counter; anchors.centerIn: parent; color: win.fg; font.pixelSize: 12; font.bold: true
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
            color: !win.best ? "transparent" : win.best.context >= 90 ? win.cErr : win.best.context >= 70 ? win.cHot : win.best.context >= 50 ? win.cWarn : win.cOk
            Behavior on width { SpringAnimation { spring: 3; damping: 0.9; epsilon: 0.5 } }
        }

        // un permiso: qué pide y los dos botones
        Item {
            visible: win.asking
            x: 16; y: 48; width: pill.width - 32; height: 60
            Text { font.family: win.fam;
                width: parent.width; elide: Text.ElideRight; color: win.fg; font.pixelSize: 13
                text: win.asker ? (win.asker.ask_tool ? win.asker.ask_tool + ": " : "") + win.asker.tool : ""
            }
            Row {
                anchors.right: parent.right; y: 26; spacing: 8
                Rectangle {
                    width: 96; height: 28; radius: win.sq(14); color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.10)
                    Text { font.family: win.fam; anchors.centerIn: parent; text: "Denegar"; color: win.fg; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; onClicked: win.send("deny") }
                }
                Rectangle {
                    width: 96; height: 28; radius: win.sq(14); color: win.accent
                    Text { font.family: win.fam; anchors.centerIn: parent; text: "Permitir"; color: win.bg; font.pixelSize: 13; font.bold: true }
                    MouseArea { anchors.fill: parent; onClicked: win.send("allow") }
                }
            }
        }

        // abierta: una tarjeta por sesión, con su equipo
        Row {                                            // las pestañas: lo de todos los días; el resto, en «Más»
            x: 16; y: 46; spacing: 4
            visible: win.shown && !win.asking
            Repeater {
                model: [{ k: "sesiones", t: "Sesiones" }, { k: "chat", t: "Chat" }, { k: "git", t: "Git" }, { k: "more", t: "Más ›" }]
                delegate: Rectangle {
                    readonly property bool on: win.panel === modelData.k || (modelData.k === "more" && ["sesiones", "chat", "git"].indexOf(win.panel) < 0)
                    width: tabLabel.width + 14; height: 24; radius: win.sq(12)
                    color: on ? win.accent : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.08)
                    border.width: win.tech ? 1 : 0; border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.22)
                    Text { font.family: win.fam; id: tabLabel; anchors.centerIn: parent; font.pixelSize: 12; color: parent.on ? win.bg : win.fg
                           text: modelData.k === "more" ? (win.moreName() || modelData.t) : modelData.t }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.panel = modelData.k }
                }
            }
        }
        PanelView {
            tech: win.tech
            x: 16; y: 84; width: pill.width - 32; height: win.panel === "containers" ? pill.height - 100 : 140
            visible: win.shown && !win.asking && win.panel !== "sesiones" && win.panel !== "chat" && win.panel !== "projects" && win.panel !== "more" && win.panel !== "themes" && win.panel !== "git"
            which: win.panel; info: snap.panels ? snap.panels : ({}); fg: win.fg; accent: win.accent
            ok: win.cOk; err: win.cErr; warn: win.cWarn; hot: win.cHot
            onSpotifyAction: action => win.send("spotify", 0, { action: action })
            onServerOpen: alias => win.send("server", 0, { alias: alias })
            onBoxOrder: (name, path) => win.send(name, 0, { target: path })
        }
        MoreView {
            tech: win.tech
            x: 16; y: 84; width: pill.width - 32; height: 140
            visible: win.shown && !win.asking && win.panel === "more"
            fg: win.fg; accent: win.accent
            onPick: key => win.panel = key
        }
        GitView {
            tech: win.tech
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "git"
            git: snap.panels && snap.panels.git ? snap.panels.git : ({})
            fg: win.fg; accent: win.accent; ok: win.cOk; err: win.cErr; warn: win.cWarn; hot: win.cHot
            onOrder: (name, text, target) => win.send(name, 0, { text: text, target: target })
        }
        ThemesView {
            tech: win.tech
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "themes"
            info: win.th; fg: win.fg; accent: win.accent
            onPick: key => win.send("theme", 0, { name: key })
            onToggleTech: win.send("tech")
        }
        ProjectsView {
            tech: win.tech
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "projects"
            groups: snap.panels && snap.panels.projects ? snap.panels.projects : []
            fg: win.fg; accent: win.accent; ok: win.cOk; err: win.cErr; hot: win.cHot
            onPick: key => { win.send("say_project", 0, { text: key }); win.panel = "chat" }
        }
        ChatView {
            tech: win.tech
            id: chatView
            x: 16; y: 84; width: pill.width - 32; height: pill.height - 100
            visible: win.shown && !win.asking && win.panel === "chat"
            chat: snap.panels && snap.panels.chat ? snap.panels.chat : ({})
            fg: win.fg; accent: win.accent; bg: win.bg; ok: win.cOk; err: win.cErr; warn: win.cWarn
            sprites: snap.panels && snap.panels.sprites ? snap.panels.sprites : ""
            agent: snap.panels && snap.panels.chat && snap.panels.chat.accent ? snap.panels.chat.accent : (win.best && win.best.accent ? win.best.accent : win.accent)
            onChoose: (what, value) => win.send("say_" + what, 0, { text: value })
            onSend: text => win.send("say", 0, { text: text })
            onAttach: path => win.send("say_attach", 0, { text: path })      // varias rutas: una por línea
            onPaste: win.send("say_paste")
            onWord: w => win.send("say_word", 0, { text: w })
            onStop: win.send("say_stop")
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
                return win.signalColor(m.signal, win.stateColor(m.state))
            }
            function ago(s) { return s < 60 ? Math.round(s) + " s" : s < 3600 ? Math.round(s / 60) + " min" : Math.floor(s / 3600) + " h " + Math.round((s % 3600) / 60) + " min" }
            // Dos pantallas en el mismo panel: la lista de PROYECTOS (una tarjeta por proyecto, con su rama) y, al
            // hacer clic en una, la PANTALLA de ese proyecto con lo que hace Claude: trabaja, espera o pide elegir.
            component Btn: Rectangle {
                property string label: ""
                property bool primary: false
                signal tapped()
                height: 26; width: bl.width + 24; radius: win.sq(13)
                border.width: win.tech ? 1 : 0; border.color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.22)
                color: primary ? (win.season ? "#d63a3a" : win.accent) : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.12)
                Text { font.family: win.fam; id: bl; anchors.centerIn: parent; font.pixelSize: 12; font.bold: parent.primary; color: parent.primary ? (win.season ? "#ffffff" : win.bg) : win.fg; text: parent.label }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.tapped() }
            }
            function stateText(m) {                  // qué está pasando, dicho en una frase
                return m.asking ? "Pide permiso" : m.state === "permission" ? "Pide permiso" : m.state === "waiting" ? (m.signal === "err" ? "Se cayó" : "Espera tu respuesta")
                     : m.state === "done" ? "Terminó" : m.state === "working" ? "Trabajando" : m.state === "alert" ? (m.label || "Aviso") : "En reposo"
            }
            readonly property var openProject: {     // el proyecto abierto (null si no hay o ya no existe)
                for (let i = 0; i < win.projects.length; i++) if (win.projects[i].proj === win.openProj) return win.projects[i]
                return null
            }
            Column {
                id: rows
                width: list.width
                spacing: 4
                Text { font.family: win.fam;                               // nada que mostrar: conectando, o de verdad sin sesiones
                    visible: !snap.sessions.length
                    width: parent.width; topPadding: 20; horizontalAlignment: Text.AlignHCenter
                    color: win.fg; opacity: 0.6; font.pixelSize: 13
                    text: win.online ? "Sin sesiones activas" : "Conectando con elyares-engineer…"
                }

                // ── pantalla 1: los proyectos ───────────────────────────────────────────────────
                Repeater {
                    model: list.openProject ? [] : win.projects
                    delegate: Column {
                        id: item
                        width: rows.width
                        spacing: 4
                        readonly property var prev: index > 0 ? win.projects[index - 1] : null
                        readonly property bool head: !prev || prev.group !== modelData.group
                        readonly property int restIdx: { let n = 0; for (let i = 0; i < index; i++) if (win.projects[i].group === "rest") n++; return n }
                        visible: modelData.group !== "rest" || restIdx < 3 || win.showRest
                        readonly property bool active: modelData.group !== "rest"
                        readonly property var lead: modelData.lead
                        Text { font.family: win.fam;
                            visible: item.head
                            topPadding: index > 0 ? 8 : 0; leftPadding: 4
                            color: win.fg; opacity: 0.55; font.pixelSize: 11; font.bold: true; font.letterSpacing: 0.6
                            text: (list.titles[modelData.group] || "Proyectos").toUpperCase()
                        }
                        Rectangle {
                            id: card
                            readonly property color accent: item.lead.accent ? item.lead.accent : win.accent
                            readonly property color tone: win.signalColor(item.lead.signal, win.ink(accent))     // verde bien, rojo mal, ámbar pregunta
                            width: parent.width; height: item.active ? 52 : 28; radius: win.sq(item.active ? 12 : 8)
                            color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, item.active ? 0.07 : 0.03)
                            border.width: 1
                            border.color: item.lead.signal ? Qt.rgba(tone.r, tone.g, tone.b, 0.45) : win.tech ? Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.22) : "transparent"
                            Behavior on color { ColorAnimation { duration: 160 } }
                            Rectangle {              // el velo del color de lo que pasó
                                anchors.fill: parent; radius: parent.radius
                                visible: item.active
                                gradient: Gradient {
                                    GradientStop { position: 0.3; color: Qt.rgba(card.tone.r, card.tone.g, card.tone.b, 0) }
                                    GradientStop { position: 1.0; color: Qt.rgba(card.tone.r, card.tone.g, card.tone.b, item.lead.signal ? 0.34 : 0.16) }
                                }
                            }
                            Rectangle { x: 0; y: 8; width: 3; height: parent.height - 16; radius: 1.5; color: card.tone }
                            Text { font.family: win.fam;                   // el estado: forma y color
                                x: 12; y: item.active ? 8 : 5; width: 18; horizontalAlignment: Text.AlignHCenter
                                color: list.tone(item.lead); font.pixelSize: 14
                                text: list.glyph(item.lead)
                            }
                            Text { font.family: win.fam;                   // proyecto · rama
                                x: 36; y: item.active ? 7 : 5; width: parent.width - 36 - right.width - 14
                                elide: Text.ElideRight; color: win.fg; font.pixelSize: item.active ? 14 : 12
                                textFormat: Text.StyledText
                                text: "<b>" + modelData.proj + "</b>" + (modelData.branch ? "  <font color='" + Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.6) + "'>⎇ " + modelData.branch + "</font>" : "")
                            }
                            Row {                    // a la derecha: cuántas sesiones, cuánto lleva así y el contexto
                                id: right
                                anchors.right: parent.right; anchors.rightMargin: 12; y: item.active ? 8 : 6
                                spacing: 8
                                Text { font.family: win.fam; color: win.fg; opacity: 0.6; font.pixelSize: 12; visible: modelData.sessions.length > 1; text: modelData.sessions.length + " sesiones" }
                                Text { font.family: win.fam; color: win.fg; opacity: 0.6; font.pixelSize: 12; visible: item.lead.state_s >= 5; text: list.ago(item.lead.state_s) }
                                Text { font.family: win.fam;
                                    visible: item.lead.context >= 70
                                    color: item.lead.context >= 90 ? win.cErr : win.cHot; font.pixelSize: 12
                                    text: Math.round(item.lead.context) + " %"
                                }
                            }
                            Text { font.family: win.fam;                   // lo que hace ahora (o lo que pide)
                                visible: item.active
                                x: 36; y: 29; width: parent.width - 48 - team.width
                                elide: Text.ElideRight; color: win.fg; opacity: 0.7; font.pixelSize: 12
                                text: item.lead.asking ? "Pide permiso" + (item.lead.ask_tool ? " · " + item.lead.ask_tool : "")
                                    : (item.lead.tool ? item.lead.tool + (item.lead.detail ? " · " : "") : "") + item.lead.detail
                            }
                            Row {                    // los subagentes que trabajan ahora
                                id: team
                                visible: item.active
                                anchors.right: parent.right; anchors.rightMargin: 12; y: 30
                                spacing: 4
                                Repeater {
                                    model: item.lead.team
                                    delegate: Rectangle {
                                        visible: modelData.busy && modelData.role !== "engineer"
                                        width: visible ? tl.width + 14 : 0; height: 16; radius: win.sq(8)
                                        readonly property color tone: modelData.accent ? modelData.accent : win.accent
                                        color: Qt.rgba(tone.r, tone.g, tone.b, 0.30)
                                        Text { font.family: win.fam; id: tl; x: 7; anchors.verticalCenter: parent.verticalCenter; color: win.fg; font.pixelSize: 10; text: modelData.role }
                                    }
                                }
                            }
                            MouseArea {              // clic: el mismo panel cambia a la pantalla de este proyecto
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { win.openProj = modelData.proj; win.send("tab", item.lead.sid) }
                            }
                        }
                    }
                }
                Text { font.family: win.fam;                               // abrir o cerrar los que pasan de 3 en reposo
                    visible: !list.openProject && win.restCount > 3
                    width: parent.width; topPadding: 4; horizontalAlignment: Text.AlignHCenter
                    color: win.fg; opacity: 0.6; font.pixelSize: 12
                    text: win.showRest ? "Ver menos" : "Ver " + (win.restCount - 3) + " más en reposo"
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.showRest = !win.showRest }
                }

                // ── pantalla 2: un proyecto por dentro ──────────────────────────────────────────
                Row {                                // ‹ Proyectos · nombre · rama
                    visible: !!list.openProject
                    width: parent.width; height: 30; spacing: 10
                    Btn { anchors.verticalCenter: parent.verticalCenter; label: "‹ Proyectos"; onTapped: win.openProj = "" }
                    Text { font.family: win.fam;
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 110; elide: Text.ElideRight; color: win.fg; font.pixelSize: 14; textFormat: Text.StyledText
                        text: list.openProject ? "<b>" + list.openProject.proj + "</b>" + (list.openProject.branch ? "  <font color='" + Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.6) + "'>⎇ " + list.openProject.branch + "</font>" : "") : ""
                    }
                }
                Repeater {
                    model: list.openProject ? list.openProject.sessions : []
                    delegate: Rectangle {
                        id: screen
                        readonly property var m: modelData
                        readonly property var steps: modelData.steps || []
                        readonly property color tone: win.signalColor(modelData.signal, win.ink(modelData.accent ? modelData.accent : win.accent))
                        width: rows.width; height: screenCol.implicitHeight + 24; radius: win.sq(12)
                        color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.07)
                        border.width: 1; border.color: Qt.rgba(tone.r, tone.g, tone.b, 0.45)
                        Rectangle { x: 0; y: 10; width: 3; height: parent.height - 20; radius: 1.5; color: screen.tone }
                        Column {
                            id: screenCol
                            x: 16; y: 12; width: parent.width - 30; spacing: 8
                            Row {                    // qué pasa ahora: forma, frase y cuánto lleva así (y la sesión, si hay varias)
                                spacing: 8
                                Text { font.family: win.fam; color: list.tone(screen.m); font.pixelSize: 15; text: list.glyph(screen.m) }
                                Text { font.family: win.fam; color: screen.tone; font.pixelSize: 14; font.bold: true; text: list.stateText(screen.m) }
                                Text { font.family: win.fam; color: win.fg; opacity: 0.55; font.pixelSize: 12; visible: screen.m.state_s >= 5; text: "· hace " + list.ago(screen.m.state_s) }
                                Text { font.family: win.fam; color: win.fg; opacity: 0.5; font.pixelSize: 12; visible: list.openProject.sessions.length > 1; text: "· #" + screen.m.sid.slice(0, 4) }
                            }
                            // permiso o pregunta: lo que pide y sus botones
                            Column {
                                visible: !!screen.m.asking; width: parent.width; spacing: 8
                                Text { font.family: win.fam; width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight; color: win.fg; font.pixelSize: 13
                                       text: (screen.m.ask_tool ? screen.m.ask_tool + ": " : "") + screen.m.tool + (screen.m.blocked ? "   (lo pide " + screen.m.blocked + ")" : "") }
                                Row {
                                    spacing: 8
                                    Btn { label: "Denegar"; onTapped: win.send("deny", 0, { sid: screen.m.sid }) }
                                    Btn { label: "Permitir"; primary: true; onTapped: win.send("allow", 0, { sid: screen.m.sid }) }
                                    Btn { label: "Ir al chat"; onTapped: { win.send("tab", screen.m.sid); win.panel = "chat" } }
                                }
                            }
                            // aviso con ficha (una alerta): su detalle y sus botones
                            Column {
                                visible: !screen.m.asking && !!screen.m.card; width: parent.width; spacing: 6
                                Text { font.family: win.fam; visible: !!screen.m.where; width: parent.width; elide: Text.ElideRight; color: win.fg; font.pixelSize: 12; font.bold: true
                                       text: screen.m.where + (screen.m.note ? "   " + screen.m.note : "") }
                                Repeater {
                                    model: screen.m.lines
                                    delegate: Text { font.family: win.fam; width: screenCol.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; color: win.fg; opacity: 0.8; font.pixelSize: 12; text: modelData }
                                }
                                Row {
                                    spacing: 8
                                    Btn { label: "Descartar"; onTapped: win.send("act", 0, { sid: screen.m.sid, key: "dismiss" }) }
                                    Repeater {
                                        model: screen.m.actions
                                        delegate: Btn { label: modelData.label; primary: index === 0
                                                        onTapped: { win.send("act", 0, { sid: screen.m.sid, key: index }); if (modelData.chat) win.panel = "chat" } }
                                    }
                                }
                            }
                            // lo que hace: la línea de tiempo, del más viejo al más nuevo; el último es «ahora» si trabaja
                            Column {
                                visible: !screen.m.asking && !screen.m.card; width: parent.width; spacing: 0
                                Text { font.family: win.fam; color: win.fg; opacity: 0.55; font.pixelSize: 11; font.bold: true; bottomPadding: 6
                                       text: screen.m.group === "work" ? "AHORA" : screen.m.state === "done" ? "LO QUE HIZO" : "LO ÚLTIMO" }
                                Text { font.family: win.fam; visible: !screen.steps.length; color: win.fg; opacity: 0.55; font.pixelSize: 12; text: "Sin pasos registrados todavía" }
                                Repeater {
                                    model: screen.steps
                                    delegate: Item {
                                        readonly property bool last: index === screen.steps.length - 1
                                        width: screenCol.width; height: Math.max(22, stepText.implicitHeight + 6)
                                        Rectangle { x: 4; y: index === 0 ? 10 : 0; width: 1; height: parent.height - (index === 0 ? 10 : 0) - (last ? parent.height - 10 : 0)
                                                    color: Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.25) }
                                        Rectangle { x: 0; y: 6; width: 9; height: 9; radius: 4.5
                                                    color: last && screen.m.group === "work" ? win.stateColor("working") : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, last ? 0.8 : 0.35) }
                                        Text { font.family: win.fam; id: stepText; x: 20; y: 3; width: parent.width - 20 - 64; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                                               color: win.fg; opacity: last ? 1 : 0.7; font.pixelSize: 12; text: modelData.text }
                                        Text { font.family: win.fam; anchors.right: parent.right; y: 4; color: win.fg; opacity: 0.5; font.pixelSize: 11
                                               text: modelData.ago_s < 5 ? "ahora" : "hace " + list.ago(modelData.ago_s) }
                                    }
                                }
                                Row {                // los subagentes que trabajan ahora
                                    topPadding: 8; spacing: 4
                                    visible: screen.m.group === "work"
                                    Repeater {
                                        model: screen.m.team
                                        delegate: Rectangle {
                                            visible: modelData.busy && modelData.role !== "engineer"
                                            width: visible ? sl.width + 14 : 0; height: 18; radius: win.sq(9)
                                            readonly property color tone: modelData.accent ? modelData.accent : win.accent
                                            color: Qt.rgba(tone.r, tone.g, tone.b, 0.30)
                                            Text { font.family: win.fam; id: sl; x: 7; anchors.verticalCenter: parent.verticalCenter; color: win.fg; font.pixelSize: 10; text: modelData.role + (modelData.detail ? " · " + modelData.detail : "") }
                                        }
                                    }
                                }
                            }
                            Btn { visible: !screen.m.asking && !screen.m.card; label: "Ir al chat"; onTapped: { win.send("tab", screen.m.sid); win.panel = "chat" } }
                        }
                    }
                }
            }
        }
    }
}
