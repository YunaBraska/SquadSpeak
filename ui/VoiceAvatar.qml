import QtQuick
import "AvatarAtlas.js" as Atlas

Item {
    id: root
    property string name: ""
    property string avatar: "mossling"
    property real level: 0
    property bool available: true
    property bool online: true
    property bool muted: false
    property bool deafened: false
    property bool sleeping: false
    property bool animated: !Theme.reducedMotion
    property bool circular: false
    property bool framed: true
    property bool music: false
    // The office places this portrait between the figure's coat and collar.
    property bool officeHead: false
    readonly property bool headReady: officeHead && circle.portraitReady
    property string provider: ""
    property bool systemMessage: false
    property string identity: name
    property double animationTime: 0
    readonly property int animationSeed: {
        let hash = 0
        for (let i = 0; i < identity.length; ++i) hash = (hash * 31 + identity.charCodeAt(i)) >>> 0
        return hash % 100000
    }
    property var atlasLayout: Atlas.forAvatar(displayAvatar, systemMessage)
    readonly property var clipRow: atlasLayout.rows[stateRow]
    readonly property real activeDuration: clipRow.duration * clipRow.repeats
    readonly property real cycleLength: activeDuration + clipRow.pause + (clipRow.pause > 0 ? animationSeed % (systemMessage ? 6000 : 1500) : 0)
    readonly property real phase: animated && online ? (animationTime + animationSeed) % cycleLength : 0
    readonly property real cycle: animated && online ? Math.floor((animationTime + animationSeed) / cycleLength) : 0
    readonly property bool canSpeak: online && available && !muted
    readonly property real activity: canSpeak && isFinite(level) && level > 0.001
        ? Math.min(1, (20 * Math.log(level) / Math.LN10 + 60) / 40) : 0
    property real speechUntil: -1
    onActivityChanged: {
        if (activity > 0) speechUntil = Infinity
        else if (speechUntil === Infinity) speechUntil = canSpeak ? animationTime + Atlas.speechHold : -1
    }
    onCanSpeakChanged: { if (!canSpeak) speechUntil = -1 }
    readonly property bool speaking: canSpeak && (activity > 0
        || (animationTime < speechUntil && animationTime >= speechUntil - Atlas.speechHold))
    readonly property int stateRow: !online ? 4 : speaking ? 1 : sleeping ? 4 : deafened ? 3 : muted ? 2 : 0
    readonly property int column: {
        if (!online || !animated) return 0
        if (clipRow.pause > 0) return Atlas.idleColumn(clipRow, cycle, phase, animationSeed)
        const clip = (cycle + animationSeed + Math.floor(cycle / 3)) % clipRow.frames.length
        return clipRow.frames.slice(0, clip).reduce(function(sum, count) { return sum + count }, 0)
            + Math.floor((phase % clipRow.duration) * clipRow.frames[clip] / clipRow.duration)
    }
    readonly property int variant: {
        let remaining = column
        for (let clip = 0; clip < clipRow.frames.length; ++clip) {
            if (remaining < clipRow.frames[clip]) return clip
            remaining -= clipRow.frames[clip]
        }
        return 0
    }
    readonly property int frame: column - clipRow.frames.slice(0, variant).reduce(function(sum, count) { return sum + count }, 0)
    readonly property string displayAvatar: session.avatars.includes(avatar) ? avatar : session.avatarFallback(avatar)
    readonly property url atlasSource: "image://portraits/" + (systemMessage ? (animated ? "system-animated" : "system") : displayAvatar) + ".png"
    readonly property string stateLabel: [qsTr("Listening"), qsTr("Speaking"), qsTr("Muted"), qsTr("Deafened"), qsTr("Sleeping")][stateRow]
    implicitWidth: 48
    implicitHeight: 48
    Accessible.role: Accessible.Graphic
    Accessible.ignored: officeHead
    Accessible.name: name + ", " + (!online ? qsTr("Offline") : available ? stateLabel : qsTr("Unavailable"))
    onOnlineChanged: circle.requestPaint()
    onCircularChanged: circle.requestPaint()
    onOfficeHeadChanged: circle.requestPaint()
    Rectangle {
        visible: root.framed && (!root.officeHead || fallback.visible)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: root.circular ? Math.min(root.width, root.height) * 0.82 : root.width
        height: root.circular ? width : root.height
        radius: root.circular || root.officeHead ? width / 2 : Theme.panelRadius
        color: root.officeHead ? "#28374d" : !root.online ? (Theme.dark ? "#333333" : "#ececec") : Theme.raised
        border.color: root.speaking ? Theme.accent : "transparent"
        border.width: 2
    }
    // Canvas artwork arrives after the first composite. Keep seats identifiable meanwhile.
    Text {
        id: fallback
        objectName: "portraitFallback"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.circular ? root.height * 0.09 : 0
        textFormat: Text.PlainText
        text: !visible ? "" : root.music ? "♫" : (Array.from(root.name.trim().replace(/^#/, ""))[0] || "•")
        font.pixelSize: Math.max(1, Math.floor(Math.min(parent.width, parent.height) * 0.48))
        font.bold: true
        color: root.officeHead ? "#fff2cf" : root.speaking ? Theme.accent : Theme.muted
        visible: root.officeHead ? !root.music && root.name.length>0 && !circle.portraitReady :
                 root.music || (root.framed && !circle.portraitReady)
        Accessible.ignored: true
    }
    SceneCanvas {
        id: circle
        objectName: "avatarCanvas"
        anchors.fill: parent
        anchors.margins: root.officeHead ? 0 : 3
        smooth: true
        visible: !root.music
        opacity: root.available ? 1 : 0.5
        readonly property url requestedAtlas: root.atlasSource
        readonly property url atlas: thumbnail.length ? thumbnail : requestedAtlas
        readonly property rect crop: Atlas.frameRect(root.atlasLayout, root.clipRow, root.column)
        // The small sheet has square cells. Preserve the original proportions when drawing.
        readonly property rect sourceFrame: thumbnail.length ?
            Qt.rect(root.column*tile,root.stateRow*tile,tile,tile) : crop
        property url loadedAtlas: ""
        property bool hasFrame: false
        readonly property bool portraitReady: hasFrame && loadedAtlas === requestedAtlas
        // Keep one thumbnail size across menus. Upgrade once if the portrait
        // grows, without reloading on every step of a zoom or resize.
        readonly property real pixels: Math.max(width,height) * pixelRatio
        readonly property int tile: 64
        property string thumbnail: ""
        onPixelsChanged: if (thumbnail.length && pixels > tile) Qt.callLater(syncImage)
        function syncImage() {
            const next = visible ? requestedAtlas : ""
            if (loadedAtlas.toString() !== next.toString()) {
                hasFrame = false
                if (loadedAtlas.toString().length) unloadImage(loadedAtlas)
                if (thumbnail.length) unloadImage(thumbnail)
                thumbnail = ""
                loadedAtlas = next
                if (next && !root.systemMessage && pixels > 0 && pixels <= tile
                        && root.atlasLayout.columns) {
                    thumbnail = "image://portraits/thumb/" + root.displayAvatar + ".png"
                    loadImage(thumbnail, Qt.size(root.atlasLayout.columns * tile, root.atlasLayout.rows.length * tile))
                } else if (next) loadImage(loadedAtlas)
            } else if (thumbnail.length && pixels > tile && !isImageLoading(loadedAtlas)) {
                loadImage(loadedAtlas)
            }
            requestPaint()
        }
        // Lobby changes may replace several sets of seats in one update.
        // Load only the final faces. Hidden views still release them immediately.
        onRequestedAtlasChanged: Qt.callLater(syncImage)
        onVisibleChanged: {
            if (visible) Qt.callLater(syncImage)
            else syncImage()
        }
        onCropChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        property real pixelRatio: Screen.devicePixelRatio
        onPixelRatioChanged: requestPaint()
        onImageLoaded: {
            if (thumbnail.length && isImageLoaded(loadedAtlas)) {
                unloadImage(thumbnail)
                thumbnail = ""
            }
            requestPaint()
        }
        Component.onCompleted: Qt.callLater(syncImage)
        onPaint: {
            const c = getContext("2d")
            c.reset()
            if (loadedAtlas !== requestedAtlas || !isImageLoaded(atlas)) return
            if (root.officeHead) {
                c.scale(width / 46, height / 43)
                c.translate(23, 73)
                c.beginPath()
                c.moveTo(-29, -83); c.lineTo(29, -83)
                c.quadraticCurveTo(30, -70, 24, -59)
                c.quadraticCurveTo(26, -53, 18, -49)
                c.quadraticCurveTo(11, -42, 0, -41)
                c.quadraticCurveTo(-11, -42, -18, -49)
                c.quadraticCurveTo(-26, -53, -24, -59)
                c.quadraticCurveTo(-30, -70, -29, -83)
                c.closePath(); c.clip()
                c.drawImage(atlas, sourceFrame.x, sourceFrame.y, sourceFrame.width, sourceFrame.height, -23, -73, 46, 43)
                if (!hasFrame) hasFrame = true
                return
            }
            if (root.circular) {
                c.shadowColor = "rgba(0, 0, 0, 0.24)"
                c.shadowBlur = 2
                c.shadowOffsetY = 1.5
            }
            const still = root.systemMessage && !root.animated
            const aspect = still ? 1 : crop.width / crop.height
            const w = Math.min(width, height * aspect), h = w / aspect
            const x = (width - w) / 2, y = (height - h) / 2
            if (still) c.drawImage(atlas, x, y, w, h)
            else c.drawImage(atlas, sourceFrame.x, sourceFrame.y, sourceFrame.width, sourceFrame.height, x, y, w, h)
            if (!root.online) {
                // Canvas reads a physical-pixel rectangle, even on scaled displays.
                const pixels = c.getImageData(0, 0, Math.round(width * pixelRatio), Math.round(height * pixelRatio))
                const data = pixels.data
                for (let i = 0; i < data.length; i += 4) {
                    const gray = Math.round(0.2126 * data[i] + 0.7152 * data[i + 1] + 0.0722 * data[i + 2])
                    data[i] = gray; data[i + 1] = gray; data[i + 2] = gray
                }
                c.clearRect(0, 0, width, height)
                // Draw the complete pixel buffer back at its logical size.
                c.scale(1 / pixelRatio, 1 / pixelRatio)
                c.putImageData(pixels, 0, 0, 0, 0, pixels.width, pixels.height)
            }
            if (!hasFrame) hasFrame = true
        }
    }
    Rectangle {
        objectName: "providerBadge"
        visible: !root.officeHead && root.provider.length > 0 && root.identity.length > 0 && !root.music && !root.systemMessage
        anchors.top: parent.top; anchors.right: parent.right
        width: Math.max(14, Math.min(20, root.width * 0.4)); height: width
        radius: Theme.smallRadius; color: root.provider === "teamspeak" ? "transparent" : Theme.surface
        ProviderIcon {
            objectName: "providerIcon"
            anchors.fill: parent; anchors.margins: 1
            provider: root.provider
        }
    }
    Row {
        visible: !root.officeHead
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Math.max(0, width - microphoneBadge.width - speakerBadge.width)
        Rectangle {
            id: microphoneBadge
            objectName: "microphoneBadge"
            visible: root.muted
            width: Math.max(14, Math.min(20, root.width * 0.4)); height: width
            radius: width / 2
            color: Theme.surface
            Glyph { anchors.fill: parent; anchors.margins: 2; symbol: "mute"; color: Theme.text; description: qsTr("Muted") }
        }
        Rectangle {
            id: speakerBadge
            objectName: "speakerBadge"
            visible: root.deafened
            width: Math.max(14, Math.min(20, root.width * 0.4)); height: width
            radius: width / 2
            color: Theme.surface
            Glyph { anchors.fill: parent; anchors.margins: 2; symbol: "deafen"; color: Theme.text; description: qsTr("Deafened") }
        }
    }
}
