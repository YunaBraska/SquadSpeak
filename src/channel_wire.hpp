#pragma once

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUuid>
#include <QtEndian>

// Bodies inside the existing length-prefixed TLS stream. Binary tags cannot
// start a JSON object. The chat envelope carries the original opaque AEAD bytes.
namespace ChannelWire {
inline constexpr quint8 Chat = 0x81, Delta = 0x82, Positions = 0x83, Move = 0x84, PlanPart = 0x85, CompressedDelta = 0x86;
inline constexpr int minMotion = 320, maxMotion = 16384, maxPackedMotion = 2048;
inline constexpr int maxMoves = 128, maxUnitColumns = 32, maxUnitRows = 1024;

inline QByteArray chat(const QString& epoch, const QByteArray& sealed) {
    QByteArray bytes;
    bytes.reserve(17 + sealed.size());
    return bytes.append(char(Chat)).append(QUuid(epoch).toRfc4122()).append(sealed);
}

inline void appendPosition(QByteArray& bytes, int x, int y, bool sitting) {
    bytes.append(char(x)).append(char(y | (sitting ? 128 : 0)));
}

inline QByteArray positions(const QJsonArray& rows) {
    QByteArray bytes;
    bytes.reserve(1 + 4 * rows.size());
    bytes.append(char(Positions));
    for (const auto& value : rows) {
        const auto row = value.toArray();
        const int id = row.at(0).toInt();
        bytes.append(char(id >> 8)).append(char(id & 255));
        appendPosition(bytes, row.at(1).toInt(), row.at(2).toInt(), row.at(3) == 1);
    }
    return bytes;
}

inline QByteArray move(const QJsonObject& action) {
    const auto room = action["room"].toInt(-1), x = action["x"].toInt(-1), y = action["y"].toInt(-1);
    if (room < 0 || room > 255 || x < 0 || x > 255 || y < 0 || y > 127 ||
        (action.contains("sit") && !action["sit"].isBool())) return {};
    QByteArray bytes(1, char(Move));
    bytes.append(char(room));
    appendPosition(bytes, x, y, action["sit"].toBool());
    return bytes;
}

// The game identifier and server clock repeat on every simulation step.
// Only dense, rectangular integer unit lists use the short form. Sparse
// edits and new fields retain the same delta semantics as other game data.
inline QByteArray payload(const QJsonObject& value, bool motionZip=false) {
    auto json = [](const QJsonObject& object) { return QJsonDocument(object).toJson(QJsonDocument::Compact); };
    if (value["kind"] != "game" || value.size() != 4 || !value["delta"].isObject() ||
        !value.contains("id") || !value.contains("now")) return json(value);
    const auto id = QUuid(value["id"].toString());
    const auto now = value["now"].toInteger(-1);
    if (id.isNull() || now < 0) return json(value);
    auto delta = value["delta"].toObject();
    auto data = delta.value("data").toObject();
    const auto units = data["units"].toArray();
    const int width = units.at(0).toArray().size();
    constexpr int header = 28;
    QByteArray bytes(header, 0);
    bytes[0] = char(Delta);
    bytes.replace(1,16,id.toRfc4122());
    qToBigEndian<qint64>(now, bytes.data()+17);
    if (width > 0 && width <= maxUnitColumns && units.size() <= maxUnitRows) {
        bytes.resize(header + units.size()*width*2);
        int pos = header;
        for (const auto& unit : units) {
            const auto row = unit.toArray();
            if (row.size() != width) break;
            for (const auto& v : row) {
                const int n = v.toInt(32768);
                if (n < -32768 || n > 32767) break;
                qToBigEndian<qint16>(qint16(n), bytes.data()+pos);
                pos += 2;
            }
        }
        if (pos == bytes.size()) {
            bytes[25] = char(width);
            qToBigEndian<quint16>(quint16(units.size()),bytes.data()+26);
            data.remove("units");
            delta.insert("data",data);
        } else bytes.truncate(header);
    }
    bytes.append(json(delta));
    // Only motion deltas. A score update can be numbers or a complete roster.
    // Keep chat, player details and full snapshots outside this path.
    if (motionZip && bytes.size() >= minMotion && bytes.size() <= maxMotion &&
        (data.contains("snakes") || data.contains("pilots") || !units.isEmpty())) {
        const auto scores=delta.value("players").toArray();
        for (const auto& score : scores)
            if (!score.isDouble()) return bytes;
        const auto packed=qCompress(bytes,1);
        if (!packed.isEmpty() && packed.size() <= maxPackedMotion && packed.size()+1 < bytes.size())
            return QByteArray(1,char(CompressedDelta)).append(packed);
    }
    return bytes;
}

inline QJsonObject unpack(const QByteArray& encoded, bool motionZip=false) {
    auto plain=encoded;
    if (!encoded.isEmpty() && quint8(encoded.front()) == CompressedDelta) {
        // Qt treats the four-byte size as an allocation hint. Bound both the
        // compressed input and the hint before inflation, then verify the result.
        if (!motionZip || encoded.size() < 6 || encoded.size() > maxPackedMotion+1) return {};
        const auto size=qFromBigEndian<quint32>(encoded.constData()+1);
        if (size < minMotion || size > maxMotion) return {};
        plain=qUncompress(encoded.mid(1));
        if (plain.size() != size || quint8(plain.front()) != Delta) return {};
    }
    if (plain.isEmpty() || quint8(plain.front()) != Delta) return QJsonDocument::fromJson(plain).object();
    if (plain.size() < 30) return {};
    const auto id = QUuid::fromRfc4122(plain.mid(1,16));
    const auto now = qFromBigEndian<qint64>(plain.constData()+17);
    const int width = quint8(plain[25]), count = qFromBigEndian<quint16>(plain.constData()+26);
    const int end = 28 + width*count*2;
    if (id.isNull() || width > maxUnitColumns || count > maxUnitRows || (!width != !count) || end >= plain.size()) return {};
    auto delta = QJsonDocument::fromJson(plain.mid(end)).object();
    if (delta.isEmpty()) return {};
    if (count) {
        if (!delta["data"].isObject()) return {};
        auto data = delta["data"].toObject();
        if (data.contains("units")) return {};
        QJsonArray rows;
        for (int pos = 28; pos < end;) {
            QJsonArray row;
            for (int i = 0; i < width; ++i, pos += 2)
                row.append(qFromBigEndian<qint16>(plain.constData()+pos));
            rows.append(row);
        }
        data.insert("units", rows);
        delta.insert("data", data);
    }
    return {{"kind","game"},{"id",id.toString(QUuid::WithoutBraces)},{"now",now},{"delta",delta}};
}

struct Packet {
    QJsonObject message;
    QByteArray sealed;
};

inline Packet decode(const QByteArray& body, bool fromHost) {
    if (body.isEmpty()) return {};
    const auto tag = quint8(body.front());
    if (tag == Chat && body.size() >= 17 + 28) {
        const auto epoch = QUuid::fromRfc4122(body.mid(1,16));
        if (epoch.isNull()) return {};
        return {{{"type","chat"},{"epoch",epoch.toString(QUuid::WithoutBraces)}},body.mid(17)};
    }
    if (tag == Move && !fromHost && body.size() == 4) {
        const QJsonObject action{{"op","move"},{"room",quint8(body[1])},{"x",quint8(body[2])},
                                 {"y",body[3] & 127},{"sit",bool(body[3] & 128)}};
        return {{{"type","office"},{"action",action}},{}};
    }
    if (tag == Positions && fromHost && body.size() > 1 && body.size() % 4 == 1 && body.size() <= 1 + maxMoves * 4) {
        QJsonArray rows;
        for (int i = 1; i < body.size(); i += 4) {
            const auto handle = qFromBigEndian<quint16>(body.constData() + i);
            if (!handle) return {};
            rows.append(QJsonArray{handle,quint8(body[i+2]),body[i+3] & 127,int(quint8(body[i+3]) >> 7)});
        }
        return {{{"type","office"},{"moves",rows}},{}};
    }
    return {};
}
}
