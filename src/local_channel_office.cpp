#include "local_channel.hpp"
#include <vector>
#include "channel_wire.hpp"
#include "chat_content.hpp"
#include <QJsonDocument>
#include <QSaveFile>
#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkInformation>
#include <QTimeZone>
#include <QRandomGenerator>
#include <QPoint>
#include <QUuid>
#include <limits>
#include <optional>
#include <tuple>

namespace {
constexpr int standardRooms=LocalChannel::standardOwnedChannelLimit, maxRooms=LocalChannel::supporterOwnedChannelLimit;
constexpr int maxItems=96, lastTheme=24, lastWall=6, lastFloor=6, lastDoorStyle=4, maxGroup=16;
constexpr int wireId=65535;
// Append-only IDs. The editor and the host share one catalogue. Send only
// the four upper bounds once, in the existing hello.
const QVariantList layers{
    QVariantList{72,8,5,1,0,97,99,100,101,7,16,4,3,6,9,10,49,50,51,2,105,106,102,103,104,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,122,123,124,125,126,127,128,129,130,134,136,78,79,80,81,82,83,84,86,87,88,89,90,91,92,93,96,52,73,46,63,76,77,11,48,12,13,15,19,20,21,22,23,24,25,26,27,28,29,30,32,33,34,35,36,37,38,39,40,41,42,43,44,45,47,53,54,55,56,57,58,59,60,61,62},
    QVariantList{14,67,68,131,132,133,76,7,77,11,48,12,85,94,95,51,17,18,31,39,57,109,115,119,122,125,128,130},
    QVariantList{64,65,66,97,73,74,75,13,48,52,2,46,53,54,55,56,60,61,62,63,76,7,16,20,22,23,25,32,40,41,42,43,58,108,109,114,116,119,122,126,127,129,135,137,138},
    QVariantList{69,70,71,98}
};
const QVariantList seats{1,5,8,10,50,72,89,102,113,117,123}, supports{0,8,9,49,72,81,88,111,118,124,134,136};
const int lastItem=[] {
    int high=0;
    for(const auto& layer:layers)
        for(const auto& id:layer.toList()) high=std::max(high,id.toInt());
    return high;
}();
constexpr int furniturePaintCount=12;
constexpr const char* photoset[]={"PIA06567","PIA20481","PIA00452","PIA17011",
                                  "PIA02879","PIA01364","PIA12348","PIA01492"};
bool between(QJsonValue v,int lo,int hi) {
    return v.isDouble() && v.toInt(lo-1)>=lo && v.toInt()<=hi;
}
bool knownStyle(const QJsonObject& room,const QJsonArray& caps) {
    const auto style=room["style"].toArray();
    return between(room["theme"],0,caps.at(3).toInt(-1)) && (style.isEmpty() ||
        (between(style.at(0),0,caps.at(1).toInt(-1)) && between(style.at(1),0,caps.at(2).toInt(-1))));
}
bool position(const QJsonObject& room,QJsonValue x,QJsonValue y) {
    const int w=room["w"].toInt(), h=room["h"].toInt();
    if(!between(x,0,w-1) || !between(y,0,h-1)) return false;
    if (room.contains("tiles")) {
        const auto cells=room.value("tiles").toString();
        const int offset=y.toInt()*w+x.toInt();
        return cells.size()==w*h && cells[offset]!='.';
    }
    const int shape=room["style"].toArray().at(2).toInt();
    if(shape==0 || y.toInt()<h*2/3) return true;
    return x.toInt()<w-w/3 && (shape==1 || x.toInt()>=w/3);
}
// Incoming snapshots may contain future IDs. Authoring remains restricted to
// the catalogue shared by the host and that editor, even for group edits.
bool validItem(const QJsonObject& room,const QJsonArray& item,int limit=wireId) {
    if (item.at(2)==105 || item.at(2)==106) {
        if (item[2].toInt()>limit || item.at(5)!=0 || !between(item.at(6),0,3) ||
            !position(room,item[0],item[1]) || !between(item[3],0,furniturePaintCount-1) || !between(item[4],0,3)) return false;
        if (item[2]==106 && item.size()==8) {
            if (item[7].isString())return item[7]!=room["id"] && item[7].toString().size()==64;
            const auto target=item[7].toArray();
            return target.size()==5 && target[0]!=room["id"] && target[0].toString().size()==64 &&
                   target[1].toString().size()==64 && !target[2].toString().isEmpty() && target[2].toString().size()<=253 &&
                   between(target[3],1,65535) && !target[4].toString().isEmpty() && target[4].toString().size()<=96;
        }
        if (item.size()!=9) return false;
        const auto code=item[7].toString(), label=item[8].toString();
        if (code.isEmpty() || label.isEmpty() || label.size()>48 || label!=label.simplified() ||
            label.contains('@') || label.contains("://") || label.contains(':') || !QHostAddress(label).isNull()) return false;
        try { if (VoiceSession::validatedName(label)!=label) return false; }
        catch (const std::invalid_argument&) { return false; }
        return LocalChannel::phoneTarget(code).value("code").toString()==code;
    }
    return (item.size()==5 || (item.size()>=6 && item.size()<=8 && between(item[5],0,3))) &&
        (item.size()<7 || between(item[6],0,3)) &&
        (item.size()<8 || (item[2]==12 && between(item[7],0,int(std::size(photoset))-1))) &&
        position(room,item[0],item[1]) && between(item[2],0,limit) && between(item[3],0,furniturePaintCount-1) &&
        between(item[4],0,3) && (item[2].toInt()>lastItem ||
        ((item.at(5)==3)==layers[3].toList().contains(item[2].toInt()))) &&
        ((item[2]!=67 && item[2]!=68 && (item[2].toInt()<131 || item[2].toInt()>133)) || item.at(5)==1) && (item.at(5)!=1 || item[1]==0);
}
int slot(const QJsonArray& item) {
    return item[0].toInt()+40*item[1].toInt()+1200*item.at(5).toInt();
}
int seatKind(const QJsonObject& room,int x,int y,int limit=wireId) {
    for(const auto v:room["items"].toArray()) {
        const auto item=v.toArray();
        const int kind=item[2].toInt();
        if(slot(item)==x+40*y && kind<=limit && (kind>lastItem || seats.contains(kind))) return kind;
    }
    return 0;
}
bool hasBoard(const QJsonArray& items) {
    return std::any_of(items.begin(),items.end(),[](auto v){return v.toArray().at(2)==51;});
}
// A placement carries the object tuple. Erase carries only x, y and layer.
bool changeItem(QJsonArray& rooms,int at,const QJsonArray& delta,int limit=wireId) {
    auto room=rooms.at(at).toObject();
    const bool erase=delta.size()==3;
    if(erase ? !position(room,delta[0],delta[1]) || !between(delta[2],0,3) : !validItem(room,delta,limit)) return false;
    auto items=room["items"].toArray();
    const int key=erase ? delta[0].toInt()+40*delta[1].toInt()+1200*delta[2].toInt() : slot(delta);
    bool found=false;
    for(int i=int(items.size())-1;i>=0;--i) {
        const auto previous=items.at(i).toArray();
        const int old=slot(previous);
        if((old==key || (key<1200 && old==key+2400)) && previous[2].toInt()>limit) return false;
        if(old==key) {
            found=true;
            if(erase) items.removeAt(i); else items[i]=delta;
        } else if(key<1200 && old==key+2400 && (erase || (delta[2].toInt()<=lastItem && !supports.contains(delta[2].toInt())))) items.removeAt(i);
    }
    if(!found) {
        if(erase) return false;
        items.append(delta);
    }
    room.insert("items",items);
    if(room.contains("ink") && !hasBoard(items)) {
        room.remove("ink");
        room.remove("mayUndo");
    }
    rooms[at]=room;
    return true;
}
// A single edit adds all layers or none. Never replace existing furniture.
bool addGroup(QJsonArray& rooms,int at,const QJsonArray& group,int limit=wireId) {
    auto room=rooms.at(at).toObject();
    auto items=room["items"].toArray();
    if(group.isEmpty() || group.size()>maxGroup || group.size()+items.size()>maxItems) return false;
    QSet<int> occupied;
    for(const auto item:items) occupied.insert(slot(item.toArray()));
    for(const auto value:group) {
        const auto item=value.toArray();
        if(!validItem(room,item,limit) || occupied.contains(slot(item))) return false;
        occupied.insert(slot(item));
        items.append(item);
    }
    room.insert("items",items);
    rooms[at]=room;
    return true;
}
bool validLook(const QJsonArray& look) {
    return look.size()==5 && between(look[0],0,19) && between(look[1],0,11)
        && between(look[2],0,27) && between(look[3],0,27) && between(look[4],0,35);
}
// A link stores its two wall offsets on the child. An unset back offset
// stays centred when resizing. Both thresholds use the same source of truth.
QPoint doorway(const QJsonObject& room,int side,int offset=-1) {
    const int w=room["w"].toInt(), h=room["h"].toInt();
    if(side%2) return {side==1?w-1:0,offset<0?h/2:offset};
    return {offset<0?w/2:offset,side==2?h-1:0};
}
// The spatial tree controls previews. Extra doors connect rooms without
// changing that tree. Both ends of an extra door share its stable ID.
QString treeDoor(const QJsonObject& child) { return "tree:"+child["id"].toString(); }
bool doorId(const QString& id) {
    if(id.startsWith("tree:")) {
        const auto key=id.mid(5);
        return key.size()==64 && std::all_of(key.cbegin(),key.cend(),[](QChar c){
            return (c>='0' && c<='9') || (c>='a' && c<='f');
        });
    }
    return id.size()==32 && std::all_of(id.cbegin(),id.cend(),[](QChar c){
        return (c>='0' && c<='9') || (c>='a' && c<='f');
    });
}
// Both ends store the same optional appearance. The open passage is implicit.
bool pairedDoor(const QJsonArray& d) { return d.size()==5 || d.size()==6; }
QJsonArray reverseDoor(const QJsonArray& d,const QJsonValue& source) {
    auto back=d;
    back[1]=source;back[2]=(d[2].toInt()+2)%4;back[3]=d[4];back[4]=d[3];
    return back;
}
struct Passage { QPoint start, end; int side; };
std::optional<Passage> passage(const QJsonArray& rooms,int at,int to,const QString& id={}) {
    if(at<0 || to<0 || at>=rooms.size() || to>=rooms.size() || at==to)return std::nullopt;
    const auto room=rooms.at(at).toObject(), next=rooms.at(to).toObject();
    const auto doors=room["doors"].toArray();
    for(const auto v:doors) {
        // Prefer the spatial doorway for an unspecified route. Explicit IDs
        // still select any parallel doorway.
        if(id.isEmpty() && (room["parent"]==to || next["parent"]==at ||
           next["gate"].toArray().at(2).toString().startsWith("tree:")))break;
        const auto d=v.toArray();
        if((!pairedDoor(d) && d.size()!=4) || d[1]!=next["id"] || (!id.isEmpty() && d[0]!=id))continue;
        const int side=d[2].toInt();
        return Passage{doorway(room,side,d[3].toInt()),pairedDoor(d)?doorway(next,(side+2)%4,d[4].toInt()):QPoint{},side};
    }
    if(next.contains("gate")) {
        const auto gate=next["gate"].toArray();
        if(!id.isEmpty() && id!=gate.at(2).toString())return std::nullopt;
        return Passage{doorway(room,gate[0].toInt(),gate[1].toInt()),{},gate[0].toInt()};
    }
    const bool back=room["parent"]==to;
    if(!back && next["parent"]!=at)return std::nullopt;
    const auto link=back?room:next;
    if(!id.isEmpty() && id!=treeDoor(link))return std::nullopt;
    const int side=(link["side"].toInt()+(back?2:0))%4, offset=link["door"].toInt();
    const int reverse=link["back"].toInt(-1);
    return Passage{doorway(room,side,back?reverse:offset),doorway(next,(side+2)%4,back?offset:reverse),side};
}
QSet<int> visibleRooms(const QJsonArray& rooms,int at) {
    QSet<int> view{at};
    for(int i=0;i<rooms.size();++i)
        if(passage(rooms,at,i))view.insert(i);
    return view;
}
QString portalAddress(const QString& address,int port) {
    return (address.contains(':') ? '['+address+']' : address)+':'+QString::number(port);
}
// 0..6 select a material, 7 follows the room finish, 8 adds garden stones.
constexpr int lastTile = 8;
bool connectedFloor(const QString& cells,int w,int h) {
    if (cells.size()!=w*h) return false;
    int first=-1,count=0;
    for (int i=0;i<cells.size();++i) if (cells[i]!='.') {
        if (cells[i]<'0' || cells[i]>QChar('0'+lastTile)) return false;
        if (first<0) first=i;
        ++count;
    }
    if (!count) return false;
    if (count==cells.size()) return true;
    auto remaining=cells;
    QList<int> todo{first};
    remaining[first]='.';
    while (!todo.empty()) {
        const int from=todo.takeLast();
        --count;
        for (const int next:{from-w,from+w,from%w?from-1:-1,from%w<w-1?from+1:-1})
            if (next>=0 && next<remaining.size() && remaining[next]!='.') {
                remaining[next]='.';
                todo.append(next);
            }
    }
    return count==0;
}

bool changeTile(QJsonArray& rooms,int index,const QJsonArray& tile) {
    auto room=rooms[index].toObject();
    const int w=room["w"].toInt(),h=room["h"].toInt();
    if (w<8 || w>36 || h<6 || h>28 || tile.size()!=3 || !between(tile[0],0,w-1)
        || !between(tile[1],0,h-1) || !between(tile[2],-1,lastTile)) return false;
    auto cells=room.value("tiles").toString();
    if (cells.isEmpty()) {
        cells=QString(w*h,'.');
        for (int p=0;p<cells.size();++p) if (position(room,p%w,p/w)) cells[p]='7';
    }
    if (cells.size()!=w*h) return false;
    const int pos=tile[1].toInt()*w+tile[0].toInt();
    cells[pos]=tile[2]==-1?QChar('.'):QChar('0'+tile[2].toInt());
    room.insert("tiles",cells);
    rooms[index]=room;
    return true;
}

// Sparse material overrides: each four-character record is x, y (base 36),
// side (north/east/south/west), material. Untouched edges inherit style[1].
// Coordinates stay stable if the floor grows or is cut back; a hidden edge's
// finish is restored if the corresponding floor edit is undone.
QString wallKey(int x,int y,int side) {
    return QString::number(x,36)+QString::number(y,36)+QString::number(side);
}
int wallRecord(const QString& walls,const QString& key) {
    for(int i=0;i<walls.size();i+=4) if(walls.mid(i,3)==key)return i;
    return -1;
}
// The same four characters as an exterior finish. A shared edge belongs
// to the cell on its left or above it. Material 7 is a walk-through opening.
constexpr int passageCode=7;
constexpr int stepX[]{0,1,0,-1}, stepY[]{-1,0,1,0};
QString partitionKey(int x,int y,int side) {
    return wallKey(x-(side==3),y-(side==0),side%2?1:2);
}
class RoomEdges {
    int width;
    QVector<quint8> blocked;
public:
    explicit RoomEdges(const QJsonObject& room):width(room["w"].toInt()) {
        const auto edges=room["partitions"].toString();
        if(edges.isEmpty())return;
        blocked.resize(width*room["h"].toInt());
        for(int i=0;i+3<edges.size();i+=4) {
            if(edges[i+3]=='7')continue;
            const int a=edges.mid(i,1).toInt(nullptr,36)+width*edges.mid(i+1,1).toInt(nullptr,36);
            const int side=edges[i+2].digitValue();
            if(side!=1 && side!=2)continue;
            const int b=a+(side==1?1:width);
            if(a<0 || b>=blocked.size())continue;
            blocked[a]|=1<<side;
            blocked[b]|=1<<((side+2)%4);
        }
    }
    bool closed(QPoint a,QPoint b) const {
        if(blocked.isEmpty())return false;
        const int side=b.x()>a.x()?1:b.x()<a.x()?3:b.y()>a.y()?2:0;
        return blocked.value(a.x()+a.y()*width)&(1<<side);
    }
};
QList<QPoint> walkingPath(const QJsonObject& room,QPoint from,QPoint to) {
    const int w=room["w"].toInt(),h=room["h"].toInt();
    if(w<1 || w>36 || h<1 || h>28 || !position(room,from.x(),from.y()) || !position(room,to.x(),to.y()))return {};
    RoomEdges edges(room);
    const int start=from.x()+from.y()*w,end=to.x()+to.y()*w;
    QVector<int> parent(w*h,-1), queue{start};
    parent[start]=start;
    for(int i=0;i<queue.size() && parent[end]<0;++i) {
        const int a=queue.at(i);
        const QPoint here(a%w,a/w);
        for(int side=0;side<4;++side) {
            const QPoint next=here+QPoint(stepX[side],stepY[side]);
            const int b=next.x()+next.y()*w;
            if(!position(room,next.x(),next.y()) || parent[b]>=0 || edges.closed(here,next))continue;
            queue.append(b);
            parent[b]=a;
        }
    }
    if(parent[end]<0)return {};
    QList<QPoint> path{to};
    for(int i=end;i!=start;i=parent[i]) {
        const int prev=parent[i];
        if(prev!=start && i-prev!=prev-parent[prev])path.prepend(QPoint(prev%w,prev/w));
    }
    return path;
}
// One base-36 digit per treatment. Bits 0..2 are the material, 3..4 the finish.
bool wallTreatment(int code,int limit) {
    return code>=0 && code<32 && (code & 7)<=limit;
}
bool validWalls(const QJsonObject& room,bool interior=false) {
    const auto field=interior?"partitions":"walls";
    if(!room.contains(field))return true;
    if(!room[field].isString())return false;
    const auto walls=room[field].toString();
    const int w=room["w"].toInt(), h=room["h"].toInt();
    if(walls.size()%4 || walls.size()>w*h*16)return false;
    QSet<QString> keys;
    for(int i=0;i<walls.size();i+=4) {
        bool validX=false,validY=false;
        const int x=walls.mid(i,1).toInt(&validX,36), y=walls.mid(i+1,1).toInt(&validY,36);
        const int side=walls[i+2].digitValue(), material=walls.mid(i+3,1).toInt(nullptr,36);
        const auto key=walls.mid(i,3);
        if(!validX || !validY || x<0 || x>=w || y<0 || y>=h || side<0 || side>3 ||
           (!wallTreatment(material,lastWall) && material!=passageCode) || key!=wallKey(x,y,side) ||
           walls[i+3]!=QString::number(material,36).front() || keys.contains(key))return false;
        if(interior && ((side!=1 && side!=2) || !position(room,x,y) ||
                !position(room,x+stepX[side],y+stepY[side])))return false;
        keys.insert(key);
    }
    return true;
}
bool changeWall(QJsonArray& rooms,int at,const QJsonArray& wall,const QJsonValue& expected,int maxMaterial,bool canEditFrame) {
    auto room=rooms[at].toObject();
    const bool interior=wall.size()==5 && wall.at(4)==true;
    if((!interior && wall.size()!=4) || !position(room,wall[0],wall[1]) || !between(wall[2],0,3) ||
       !between(wall[3],-1,31))return false;
    const int x=wall[0].toInt(),y=wall[1].toInt(),side=wall[2].toInt(),material=wall[3].toInt();
    if(material!=-1 && !wallTreatment(material,maxMaterial) && material!=passageCode)return false;
    if(interior!=position(room,x+stepX[side],y+stepY[side]))return false;
    // Both ends of every kind of doorway own their threshold. A finish may
    // remain underneath a newly added door, but the opening cannot be painted.
    const QPoint point(x,y);
    if(!interior && material==passageCode) {
        const int offset=side%2?y:x;
        if(point!=doorway(room,side,offset) || offset<1 || offset>=room[side%2?"h":"w"].toInt()-1)return false;
        if(side==0)for(const auto v:room["items"].toArray())
            if(v.toArray().at(5)==1 && v.toArray().at(0)==x)return false;
    }
    for(const auto value:room.value("doors").toArray()) {
        const auto door=value.toArray();
        if(door[2]==side && doorway(room,side,door[3].toInt())==point)return false;
    }
    for(int i=0;i<rooms.size();++i) {
        const auto other=rooms[i].toObject();
        if(other["parent"]!=at && room["parent"]!=i)continue;
        const auto route=passage(rooms,at,i,treeDoor(room["parent"]==i?room:other));
        if(route && route->side==side && route->start==point)return false;
    }
    const auto field=interior?"partitions":"walls";
    auto walls=room[field].toString();
    const auto key=interior?partitionKey(x,y,side):wallKey(x,y,side);
    const int record=wallRecord(walls,key), prior=record<0?-1:walls.mid(record+3,1).toInt(nullptr,36);
    if(!interior && !canEditFrame && (material==passageCode || prior==passageCode))return false;
    if(!expected.isUndefined() && expected!=prior)return false;
    if(record>=0)walls.remove(record,4);
    if(material>=0)walls.insert(record<0?walls.size():record,key+QString::number(material,36));
    if(walls.isEmpty())room.remove(field);else room.insert(field,walls);
    rooms[at]=room;
    return true;
}

bool validRooms(const QJsonArray& rooms,int view=-1) {
    if(rooms.isEmpty() || rooms.size()>maxRooms) return false;
    QSet<int> doors, gates;
    QSet<QString> ids;
    if(view>=0 && !rooms.at(view).toObject().contains("w"))return false;
    for(int i=0;i<rooms.size();++i) {
        if(!rooms[i].isObject())return false;
        const auto room=rooms[i].toObject();
        if(view>=0 && room.isEmpty())continue;
        const auto name=room["name"].toString();
        const auto style=room["style"].toArray();
        if(room.contains("style") && ((style.size()!=4 && (style.size()!=6 || !between(style[4],0,3) || !between(style[5],0,3))) ||
           !between(style[0],0,wireId) ||
           !between(style[1],0,wireId) || !between(style[2],0,2) || !between(style[3],0,lastDoorStyle))) return false;
        if(room.contains("mayUndo") && (!room.contains("ink") || room["mayUndo"]!=true))return false;
        if(room.contains("ink")) {
            const auto ink=room["ink"].toArray();
            if(ink.isEmpty() || !hasBoard(room["items"].toArray()) || !ChatHistory::validBoard(ink))return false;
        }
        const auto id=room["id"].toString();
        if(id.size()!=64 || ids.contains(id) || !std::all_of(id.cbegin(),id.cend(),[](QChar c){
            return (c>='0' && c<='9') || (c>='a' && c<='f');
        }))return false;
        ids.insert(id);
        if(view>=0 && room.contains("gate")) {
            const auto here=rooms[view].toObject();
            const auto gate=room["gate"].toArray();
            if(room.size()!=3 || name.isEmpty() || name.toUcs4().size()>64 || gate.size()!=3 || !doorId(gate[2].toString()) ||
               !between(gate[0],0,3) || !between(gate[1],1,here[gate[0].toInt()%2?"h":"w"].toInt()-2))return false;
            const auto edge=doorway(here,gate[0].toInt(),gate[1].toInt());
            const int key=view*160+gate[0].toInt()*40+gate[1].toInt();
            if(!position(here,edge.x(),edge.y()) || gates.contains(key))return false;
            gates.insert(key);
            continue;
        }
        if(room.size()!=8+int(room.contains("tiles"))+int(room.contains("walls"))+int(room.contains("partitions"))+int(room.contains("side"))+int(room.contains("back"))+int(room.contains("style"))+int(room.contains("doors"))+int(room.contains("ink"))+int(room.contains("mayUndo")) || !room["name"].isString() || name.toUcs4().size()>64 || name.simplified().isEmpty()
            || !between(room["w"],8,36) || !between(room["h"],6,28) || !between(room["theme"],0,wireId)
            || !room["items"].isArray() || room["items"].toArray().size()>maxItems) return false;
        if (!validWalls(room) || !validWalls(room,true) || (room.contains("tiles") && !connectedFloor(room["tiles"].toString(),room["w"].toInt(),room["h"].toInt()))) return false;
        if(room["parent"]!=-1) {
            if(!between(room["parent"],0,rooms.size()-1))return false;
            int ancestor=i;
            for(int depth=0;ancestor!=-1;++depth) {
                if(depth>=rooms.size() || ancestor<0 || ancestor>=rooms.size())return false;
                ancestor=rooms[ancestor].toObject()["parent"].toInt(-1);
            }
            const int parent=room["parent"].toInt(), door=room["door"].toInt();
            if(room.contains("side") && !between(room["side"],0,3)) return false;
            const int side=room["side"].toInt(), reverse=(side+2)%4;
            const auto from=rooms[parent].toObject();
            if(!between(room["door"],1,from[side%2?"h":"w"].toInt()-2)) return false;
            if(room.contains("back") && !between(room["back"],1,room[side%2?"h":"w"].toInt()-2))return false;
            const auto start=doorway(from,side,door), end=doorway(room,reverse,room["back"].toInt(-1));
            const int key=parent*160+side*40+door, back=i*160+reverse*40+(side%2?end.y():end.x());
            if(!position(from,start.x(),start.y()) || !position(room,end.x(),end.y()) ||
               doors.contains(key) || doors.contains(back)) return false;
            doors.insert(key);
            doors.insert(back);
        } else if(room["parent"]!=-1 || room["door"]!=-1 || room.contains("side") || room.contains("back")) return false;
        QSet<int> cells, tables;
        for(const auto item:room["items"].toArray()) {
            const auto v=item.toArray();
            if(!validItem(room,v) || cells.contains(slot(v))) return false;
            cells.insert(slot(v));
            if(v.at(5).toInt()==0 && (v[2].toInt()>lastItem || supports.contains(v[2].toInt()))) tables.insert(slot(v));
        }

        for(const int cell:std::as_const(cells))
            if(cell>=2400 && cell<3600 && !tables.contains(cell-2400)) return false;
    }
    for(int i=0;i<rooms.size();++i) {
        const auto room=rooms[i].toObject();
        const auto list=room["doors"].toArray();
        if(room.contains("doors") && (!room["doors"].isArray() || list.size()>32))return false;
        QSet<QString> idsHere;
        for(const auto value:list) {
            const auto d=value.toArray();
            if((!pairedDoor(d) && d.size()!=8 && !(view>=0 && d.size()==4)) ||
               !doorId(d[0].toString()) || d[0].toString().startsWith("tree:") ||
               idsHere.contains(d[0].toString()) || !d[1].isString() ||
               d[1].toString().size()!=64 || !between(d[2],0,3) ||
               !between(d[3],1,room[d[2].toInt()%2?"h":"w"].toInt()-2))return false;
            idsHere.insert(d[0].toString());
            const int side=d[2].toInt(), offset=d[3].toInt();
            const auto point=doorway(room,side,offset);
            const int key=i*160+side*40+offset;
            if(!position(room,point.x(),point.y()) || doors.contains(key))return false;
            doors.insert(key);
            if(side==0)for(const auto item:room["items"].toArray())
                if(slot(item.toArray())==1200+offset)return false;
            if(d.size()==8) {
                if(d[1].toString().isEmpty() || d[4].toString().size()!=64 ||
                   d[5].toString().isEmpty() || d[5].toString().size()>253 ||
                   !between(d[6],1,65535) || d[7].toString().isEmpty() || d[7].toString().size()>96)return false;
            } else if(pairedDoor(d) && (!d[4].isDouble() || (d.size()==6 && !between(d[5],1,lastDoorStyle))))return false;
        }
    }
    for(int i=0;i<rooms.size();++i) {
        const auto child=rooms[i].toObject();
        if(view<0)for(const auto value:child["doors"].toArray()) {
            const auto d=value.toArray();
            if(!pairedDoor(d))continue;
            int target=-1;
            for(int j=0;j<rooms.size();++j)if(rooms[j].toObject()["id"]==d[1])target=j;
            if(target<0 || target==i)return false;
            const auto other=rooms[target].toObject();
            if(!between(d[4],1,other[(d[2].toInt()%2)?"h":"w"].toInt()-2))return false;
            const auto reverse=reverseDoor(d,child["id"]);
            const auto list=other["doors"].toArray();
            if(std::none_of(list.begin(),list.end(),[&](auto v){return v.toArray()==reverse;}))return false;
        }
        if(child["parent"].toInt(-1)<0)continue;
        for(const auto v:rooms.at(child["parent"].toInt()).toObject()["items"].toArray())
            if(child["side"].toInt()==0 && slot(v.toArray())==1200+child["door"].toInt()) return false;
        if(child["side"]==2)
            for(const auto v:child["items"].toArray())
                if(slot(v.toArray())==1200+child["back"].toInt(child["w"].toInt()/2)) return false;
    }
    return true;
}
// Templates are expanded only on creation. Afterwards these are ordinary editable objects.
QJsonArray furnish(const QJsonObject& room,const QString& lobbyId={}) {
    const int w=room["w"].toInt(), h=room["h"].toInt(), t=room["theme"].toInt();
    QJsonArray items;
    const auto add=[&](int x,int y,int kind,int paint,int mount=0){
        if(!position(room,x,y) || (room["side"]==2 && mount==1 && x==w/2)) return;
        const QJsonArray entry{x,y,kind,paint,0,mount};
        for(const auto old:items) if(slot(entry)==slot(old.toArray())) return;
        items.append(entry);
    };
    if(t==8) {
        QRandomGenerator random(lobbyId.left(8).toUInt(nullptr,16));
        const int center=w/2, inset=(w+1)/4, row=std::min(3,h/2);
        const int accent=random.bounded(6);
        if(!lobbyId.isEmpty()) {
            // The starter lobby has a fixed 15 × 11 plan. Keep two entrances per
            // alcove and leave both central aisles open for visitors and building.
            add(1,1,7,3); add(3,1,36,accent); add(1,3,117,5); add(3,3,117,5); add(4,1,115,5);
            add(10,1,87,8); add(12,1,89,6); add(13,1,134,9); add(13,1,135,7,2);
            add(13,3,91,accent); add(11,2,70,7,3);
            add(1,8,51,2); add(3,8,0,8); add(3,8,97,2,2);
            add(0,10,2,6); add(3,10,123,1); add(4,9,134,9); add(4,9,137,2,2);
            add(7,3,45,5); add(6,1,104,2); add(8,1,104,6);
            add(1,5,103,10); add(3,5,102,9); add(13,5,103,10);
            add(11,7,136,9); add(11,7,46,3,2); add(13,7,9,2);
            add(11,9,123,2); add(12,9,70,1,3); add(12,9,134,9);
            add(12,9,138,7,2); add(13,9,123,2);
            return items;
        }
        add(center,row,45,5);
        for(int side:{0,1}) {
            const auto x=[&](int fromEdge){return side?w-1-fromEdge:fromEdge;};
            add(x(inset),row,102,side?9:8);
            add(x(1),1,104,side?6:2);
            if(h>=8)add(x(2),h-2,104,side?2:6);
            add(x(1+inset/3),h/2,103,10);
            if(w>=12 && h>=9) {
                add(x(4),1,103,10);
                add(x(4),h-2,91,(accent+side*2)%6);
                add(x(1),row,92,6);
                add(x(1),h-4,91,(accent+side)%6);
            }
        }
        return items;
    }
    if(t>=17) {
        // Editable room kits. Each row describes the focal point and two
        // mirrored pairs, with an accent and a second colour.
        struct Kit { int center, back, front, accent, trim; };
        static constexpr Kit kits[]{
            {110,107,108,6,9}, {111,112,113,1,7}, {114,115,117,4,0}, {118,49,117,5,1},
            {120,121,123,3,9}, {124,79,113,2,8}, {127,128,108,0,3}, {129,24,123,1,6}
        };
        static_assert(std::size(kits)==lastTheme-16);
        const auto kit=kits[t-17];
        const int center=w/2, row=h/2+1;
        const bool roomy=w>=10 && h>=8;
        add(center,2,kit.center,kit.accent);
        if(t==18)add(center,2,75,7,2);
        if(t==22)add(center,2,116,3,2);
        if(t==24)add(center,0,122,3,1);
        for(int dir:{-1,1}) {
            const int edge=dir<0?1:w-2, inner=edge-dir;
            add(edge,1,kit.back,kit.trim);
            add(edge,0,t==19||t==20||t==22?119:t==23?125:t==24?130:67,kit.trim,1);
            if(t==17 || t==21) {
                add(center+dir,1,t==17?104:4,6);
                add(inner,h-2,kit.front,kit.accent);
                if(roomy) {
                    add(inner,2,t==17?112:120,t==17?4:9);
                    add(edge,row-2,t==17?107:104,6);
                    add(edge,row,t==17?93:108,8);
                    add(center+dir*2,row,t==17?90:121,t==17?5:1);
                }
            } else if(t==20 || t==22) {
                add(center+dir,2,kit.front,kit.trim);
                if(roomy) {
                    add(inner,row,kit.center,kit.accent);
                    add(inner,row+1,kit.front,kit.trim);
                    add(inner-dir,row,kit.front,kit.trim);
                    add(inner,2,t==20?6:9,9);
                    add(edge,h-2,2,6);
                    if(t==22)add(inner,row,126,3,2);
                }
            } else {
                if(t==18)add(center+dir,2,113,1);
                add(inner,row,111,kit.trim);
                add(inner,row,t==18?75:t==24?20:116,kit.accent,2);
                add(inner,row-1,kit.front,kit.accent);
                if(roomy) {
                    add(inner,row+1,kit.front,kit.accent);
                    add(edge,h-2,t==18?107:t==19?36:t==24?25:112,t==18?6:kit.trim);
                    add(center+dir*2,1,t==18?109:t==19?115:t==24?25:103,kit.accent);
                    add(edge,3,t==18?108:t==19?38:t==24?103:128,kit.trim);
                }
            }
        }
        if(t==21 || t==24)add(center,row,71,t==21?9:1,3);
        if(t==19 || t==23)add(center,row,70,kit.accent,3);
        if(t==18)add(center,2,71,8,3);
        if(t==19)add(center,0,125,0,1);
        return items;
    }
    if(t>=13) {
        const int center=w/2;
        for(int x=center-1;x<=center+1;++x) add(x,0,67,10,1);
        switch(t) {
        case 13: // Kitchen
            add(1,1,79,11);add(2,1,78,10);add(3,1,81,9);
            add(w-3,1,80,2);add(w-2,1,81,9);add(w-2,1,97,7,2);
            add(2,0,94,9,1);add(w-2,0,94,9,1);
            add(center,3,0,9);add(center-2,3,5,1);add(center+2,3,5,1);
            add(1,h-2,4,8);add(w-2,h-2,2,6);
            break;
        case 14: // Bathroom
            add(1,1,84,5);add(3,1,86,2);add(2,0,85,11,1);
            add(w-2,1,82,11);add(w-3,1,95,5);add(center,3,70,5,3);
            add(2,h-2,83,11);add(w-2,h-2,2,7);
            break;
        case 15: // Bedroom
            add(center,2,89,0);add(1,1,87,9);add(w-2,1,4,7);
            for(const int x:{center-2,center+2}) {add(x,2,88,9);add(x,2,74,3,2);}
            add(center,3,71,8,3);add(1,h-2,5,4);add(w-2,h-2,3,3);
            add(w-2,0,12,9,1);
            break;
        case 16: // Atrium
            for(const int x:{1,w-2}) {add(x,1,92,6);add(x,3,91,9);add(x,h-2,4,9);}
            add(center,2,90,5);add(center-1,h-2,93,7);add(center+1,h-2,96,1);
            break;
        }
        return items;
    }
    if(t==12) {
        const int center=w/2;
        for(int x=center-2;x<=center+2;++x) add(x,0,68,9,1);
        for(int x:{1,w-2}) {
            add(x,1,4,8);
            add(x,3,3,3);
        }
        add(center,3,71,8,3);
        add(center,3,0,9);
        add(center,3,75,7,2);
        for(int x:{center-2,center+2}) {
            add(x,2,72,9);
            add(x,2,x<center?64:65,10,2);
            add(x,3,5,8);
        }
        if(h>=8) {
            add(center-2,5,1,6);
            add(center+2,5,1,1);
            add(center,5,52,10);
        }
        return items;
    }
    constexpr int feature[]{2,9,4,7,16,24,40,47,45,6,9,6};
    constexpr int decor[]{52,75,60,32,19,25,42,59,2,43,38,51};
    constexpr int accent[]{2,9,5,4,0,1,4,5,2,9,1,5};
    const int a=accent[t];
    for(int x:{1,w-2}) {
        add(x,0,t==3?12:14,a,1);
        add(x,1,t==3?3:feature[t],a);
        add(x,3,decor[t],3);
    }
    add(w/2,0,t==3?7:11,10,1);
    if(t==3) {
        for(int y=2;y<h-1;y+=2)for(int x=2;x<w-1;x+=2)
            if(std::abs(x-w/2)>1)add(x,y,5,4);
    } else if(t==2 || t==6) {
        add(w/2,2,feature[t],a);
        for(int x:{w/2-2,w/2+2}) {add(x,3,1,a);add(x,h-2,4,6);}
    } else {
        for(int x=2;x<w-2;x+=3) {
            add(x,2,t==11?8:t==1||t==10?9:0,a);
            add(x,3,5,a);
            if(t!=11 && t!=1 && t!=10)add(x,2,decor[t],7,2);
        }
        add(w/2-1,h-2,1,a);add(w/2+1,h-2,3,3);
    }
    return items;
}
QJsonObject gardenRoom(const QString& host) {
    QJsonObject garden{{"name",""},{"w",15},{"h",11},{"parent",-1},{"door",-1},
                       {"theme",8},{"style",QJsonArray{2,5,0,0}}};
    // Ordinary editable floor and partition records, identical to hand-built rooms.
    const int w=garden["w"].toInt(), h=garden["h"].toInt();
    QString tiles(w*h,'7'), walls;
    const auto nook=[&](int left,int top,QChar floor,QChar wall) {
        const int edgeX=left==0?4:left-1;
        const int edgeY=top==0?3:top-1;
        for(int y=top;y<top+4;++y) {
            for(int x=left;x<left+5;++x) tiles[y*w+x]=floor;
            walls+=partitionKey(edgeX,y,1)+(y==top+(top==0?2:1)?QChar('7'):wall);
        }
        for(int x=left;x<left+5;++x)
            walls+=partitionKey(x,edgeY,2)+(x==left+2?QChar('7'):wall);
    };
    nook(0,0,'3','4');   // Arcade
    nook(10,0,'0','3');  // Dressing room
    nook(0,7,'4','3');   // Whiteboard and reading
    nook(10,7,'0','3');  // Coffee and music
    garden.insert("tiles",tiles);
    garden.insert("partitions",walls);
    garden.insert("items",furnish(garden,host));
    return garden;
}
}

// Only furniture, geometry and the parent channel ID are stored. Adding,
// renaming or deleting through the normal channel UI changes the same plan.
// Keep unknown local extensions on disk, never copy them to another participant.
static constexpr const char* layoutKeys[] = {
    "w","h","theme","items","parent","door","tiles","walls","partitions","style","side","back","doors"
};

static QJsonObject layoutFields(const QJsonObject& source) {
    QJsonObject room;
    for(const auto key:layoutKeys) room.insert(key,source.value(key));
    return room;
}

static QJsonObject layoutFor(const QJsonObject& room,const QJsonArray& rooms,QJsonObject saved={}) {
    for(const auto key:layoutKeys) saved.insert(key,room.value(key));
    for(const auto key:{"id","name","ink","mayUndo"}) saved.remove(key);
    const int parent=saved.take("parent").toInt(-1);
    if(parent>=0) saved.insert("parent",rooms[parent].toObject()["id"]);
    else saved.remove("door");
    return saved;
}

const QJsonArray& LocalChannel::officePlan() {
    if(service_)return service_->officePlan();
    if(!officePlan_.isEmpty())return officePlan_;
    const auto layouts=extensions_.value("channelLayouts").toObject();
    auto ids=ownedIds_;
    ids.prepend(ownId());
    QJsonArray rooms;
    for(const auto& id:ids) {
        const auto* channel=ownChannel(id);
        if(!channel)return officePlan_;
        auto room=layouts.contains(id)?layoutFields(layouts[id].toObject()):gardenRoom(id);
        room.insert("id",id);
        room.insert("name",channel->channelName());
        const int parent=ids.indexOf(room["parent"].toString());
        room.insert("parent",parent);
        if(parent<0)room.insert("door",-1);
        rooms.append(room);
    }
    if(validRooms(rooms))officePlan_=rooms;
    return officePlan_;
}

bool LocalChannel::storeRooms(const QJsonArray& rooms,int first,int second) {
    auto* host=service_?service_:this;
    auto layouts=host->extensions_.value("channelLayouts").toObject();
    for(const int index:{first,second}) if(index>=0) {
        const auto room=rooms[index].toObject();
        const auto id=room["id"].toString();
        layouts.insert(id,layoutFor(room,rooms,layouts.value(id).toObject()));
    }
    if(!host->saveExtension("channelLayouts",layouts))return false;
    host->officePlan_=rooms;
    return true;
}

namespace {
QJsonObject profileBookmark(const QJsonObject& room) {
    QJsonObject result;
    for (const auto* key : {"name","address","port","deviceId","protocol","providerChannel"})
        if (room.contains(key)) result.insert(key,room[key]);
    return result;
}
}

bool LocalChannel::exportProfile(const QUrl& url) const {
    if (!url.isLocalFile() || !url.host().isEmpty() || hostOnly_ || remoteMode()) return false;
    auto profile = session_.portablePreferences();
    profile.insert("format","SquadSpeak");
    profile.insert("version",1);
    if (validLook(extensions_["officeLook"].toArray())) profile.insert("look",extensions_["officeLook"]);
    QJsonArray rooms;
    for (auto it=savedChannels_.constBegin(); it!=savedChannels_.constEnd(); ++it) {
        const auto room = it.value().toObject();
        if (ownChannel(it.key()) || room["deviceId"] == ownId()) continue;
        auto bookmark = profileBookmark(room);
        bookmark.insert("id",it.key());
        rooms.append(bookmark);
    }
    profile.insert("rooms",rooms);
    const auto data=QJsonDocument(profile).toJson(QJsonDocument::Compact);
    QSaveFile file(url.toLocalFile());
    return data.size()<=1024*1024 && file.open(QIODevice::WriteOnly) &&
        file.setPermissions(QFile::ReadOwner|QFile::WriteOwner) && file.write(data)==data.size() && file.commit();
}

bool LocalChannel::importProfile(const QUrl& url) {
    if (!url.isLocalFile() || !url.host().isEmpty() || hostOnly_ || remoteMode()) return false;
    QFile file(url.toLocalFile());
    if (!file.open(QIODevice::ReadOnly) || file.size()>1024*1024) return false;
    const auto profile=QJsonDocument::fromJson(file.read(1024*1024+1)).object();
    if (profile["format"]!="SquadSpeak" || profile["version"].toInt()!=1 || !profile.contains("userName")
        || (profile.contains("look") && !validLook(profile["look"].toArray()))
        || (profile.contains("rooms") && !profile["rooms"].isArray())) return false;
    auto rooms=savedChannels_;
    for (const auto value:profile["rooms"].toArray()) {
        const auto entry=value.toObject();
        const auto id=entry["id"].toString(), provider=entry["protocol"].toString();
        if (!validId(id) || !displayName(entry["name"]) || !validEndpointHost(entry["address"].toString())
            || !between(entry["port"],1,65535) || (entry.contains("deviceId") && !validId(entry["deviceId"].toString()))
            || (entry.contains("protocol") && !entry["protocol"].isString())
            || (!provider.isEmpty() && provider!="teamspeak" && provider!="mumble")
            || (entry.contains("providerChannel") && (!entry["providerChannel"].isString() || entry["providerChannel"].toString().size()>256))) return false;
        if (rooms.contains(id) || ownChannel(id) || entry["deviceId"]==ownId()) continue;
        auto room = profileBookmark(entry);
        room.insert("autoJoin",false);
        room.insert("lastJoined",0);
        rooms.insert(id,room);
    }
    const auto before=session_.portablePreferences();
    if (!session_.applyPreferences(profile)) return false;
    const auto old=extensions_;
    if (profile.contains("look")) extensions_.insert("officeLook",profile["look"]);
    if ((old!=extensions_ || rooms!=savedChannels_) && !persist(approved_,attempts_,requestsAllowed_,endpointPins_,control_,security_,&rooms)) {
        extensions_=old;
        session_.applyPreferences(before);
        return false;
    }
    emit hostsChanged();
    if (profile.contains("look") && joined()) officeAction(joinedHostId_,{{"op","look"},{"look",profile["look"].toVariant()}});
    return true;
}

bool LocalChannel::saveExtension(const QString& key,const QJsonValue& value) {
    const auto before=extensions_.value(key);
    if(before==value) return true;
    extensions_.insert(key,value);
    if(persist(approved_,attempts_,requestsAllowed_,endpointPins_,control_,security_)) return true;
    extensions_.insert(key,before);
    return false;
}

namespace {
// URLs are built locally. No service receives host, channel or member IDs.
void fetch(QObject* owner,const QUrl& url,int limit,std::function<void(const QByteArray&)> done,int timeoutMs=12000) {
    auto* manager=new QNetworkAccessManager(owner);
    QNetworkRequest req(url);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute,false);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    req.setAttribute(QNetworkRequest::CookieLoadControlAttribute,QNetworkRequest::Manual);
    req.setAttribute(QNetworkRequest::CookieSaveControlAttribute,QNetworkRequest::Manual);
    req.setHeader(QNetworkRequest::UserAgentHeader,"SquadSpeak/1 (+https://github.com/YunaBraska/SquadSpeak)");
    auto* reply=manager->get(req);
    reply->setReadBufferSize(limit+1);
    QObject::connect(reply,&QNetworkReply::readyRead,reply,[reply,limit]{
        if(reply->bytesAvailable()>limit) reply->abort();
    });
    QTimer::singleShot(timeoutMs,reply,[reply]{if(!reply->isFinished()) reply->abort();});
    QObject::connect(reply,&QNetworkReply::finished,owner,[reply,limit,done=std::move(done)]{
        if(reply->error()!=QNetworkReply::NoError || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute)!=200 ||
           reply->bytesAvailable()>limit) return done({});
        done(reply->readAll());
    });
}
QJsonArray weatherSummary(const QByteArray& body) {
    const auto doc=QJsonDocument::fromJson(body).object();
    const auto current=doc["current_condition"].toArray().at(0).toObject();
    const auto sun=doc["weather"].toArray().at(0).toObject()["astronomy"].toArray().at(0).toObject();
    const auto rise=QLocale::c().toTime(sun["sunrise"].toString(),"hh:mm AP");
    const auto set=QLocale::c().toTime(sun["sunset"].toString(),"hh:mm AP");
    bool valid=false;
    const int code=current["weatherCode"].toString().toInt(&valid);
    if(!valid || code<113 || code>395 || !rise.isValid() || !set.isValid() || rise>=set) return {};
    const auto lat=doc["nearest_area"].toArray().at(0).toObject()["latitude"].toString().toDouble();
    const bool snow=code==179 || code==182 || code==227 || code==230 || (code>=317 && code<=350) ||
                    (code>=362 && code<=377) || code>=392;
    const int state=code==113?0 : snow?3 : code==200 || code>=386?4 :
                    code<=143 || code==248 || code==260?1 : 2;
    return {rise.msecsSinceStartOfDay()/60000,set.msecsSinceStartOfDay()/60000,state,int(lat<0)};
}
bool validSky(const QJsonArray& sky) {
    return sky.size()==4 && between(sky[0],0,1439) && between(sky[1],1,1440)
        && sky[1].toInt()-sky[0].toInt()>=30 && between(sky[2],0,4) && between(sky[3],0,1);
}
bool validCity(const QString& city) {
    return city.size()>=2 && city.size()<=64 && city.front().isLetter() &&
        std::all_of(city.cbegin(),city.cend(),[](QChar c){
            return c.isLetter() || c.isMark() || c==' ' || c=='-' || c=='\'' || c==',';
        });
}
QString zoneCity() {
    const auto zone=QString::fromUtf8(QTimeZone::systemTimeZoneId());
    if(!zone.contains('/') || zone.startsWith("Etc/")) return {};
    const auto name=zone.section('/',-1).replace('_',' ');
    return validCity(name)?name:QString{};
}

// Trips contain [species, host start ms, ms per tile, arrival, ...cells].
// Cells use the same stride as furniture slots. Arrival 1 sleeps, 2 celebrates.
// A route is sent once. A late viewer samples it at the current host time.
constexpr int roomStride=1200, firstCell=4, maxSteps=64;
QJsonArray emptyTrips(int count) {
    QJsonArray rows;
    for(int i=0;i<count;++i) rows.append(QJsonArray{});
    return rows;
}
int petCell(const QJsonArray& row,qint64 now) {
    if(row.isEmpty())return -1;
    const auto step=std::clamp<qint64>((now-row[1].toInteger())/row[2].toInt(),0,row.size()-firstCell-1);
    return row.at(firstCell+step).toInt();
}
bool validTrip(const QJsonValue& value,const QJsonArray& rooms) {
    if(!value.isArray())return false;
    const auto row=value.toArray();
    if(row.isEmpty())return true;
    if(row.size()<firstCell+1 || row.size()>firstCell+1+maxSteps || !between(row[0],1,11)
       || row[1].toInteger(-1)<0 || row[1].toInteger()>253402300799999LL
       || !between(row[2],200,1200) || !between(row[3],0,2))return false;
    std::optional<RoomEdges> edges;
    for(int i=firstCell;i<row.size();++i) {
        const int cell=row[i].toInt(-1);
        const auto room=rooms.at(cell/roomStride).toObject();
        if(cell<0 || !position(room,cell%40,cell%roomStride/40))return false;
        if(i==firstCell)continue;
        const int last=row[i-1].toInt();
        const QPoint a(last%40,last%roomStride/40), b(cell%40,cell%roomStride/40);
        if(last/roomStride==cell/roomStride) {
            if((a-b).manhattanLength()!=1)return false;
            if(room.contains("partitions")) {
                if(!edges)edges.emplace(room);
                if(edges->closed(a,b))return false;
            }
        } else {
            edges.reset();
            const auto door=passage(rooms,last/roomStride,cell/roomStride);
            if(!door || door->start!=a || door->end!=b)return false;
        }
    }
    return true;
}
// Derived from the host, slot and species. The clock changes the pet's current
// interest, never its temperament. Clients only receive the resulting route.
struct Temperament {
    quint32 seed;
    int affinity, curiosity, activity, quiet, trust, attachment;
    int period(int kind) const {
        return (kind==4?91000:kind==2?47000:66000)+quiet*180-activity*110;
    }
    int delay() const { return 4000+20*(99-trust)+10*(99-activity); }
    bool seeksCompany(int kind,quint32 epoch) const {
        return kind==1 ? BotProfile::mix(seed^epoch)%100<quint32(affinity) : affinity>=55;
    }
    bool crowded(int count) const {return count>=3+(99-quiet)/45;}
};
Temperament temperament(const QString& channel,int index,int kind) {
    const auto seed=BotProfile::mix(channel.left(8).toUInt(nullptr,16)^quint32(31*index+kind));
    const auto roll=[seed](quint32 key){return int(BotProfile::mix(seed+key)%100);};
    const bool pack=kind==2 || kind==6 || kind==7 || kind==9;
    const int affinity=pack?55+roll(1)*45/100:kind==1?25+roll(1)/2:kind==3?roll(1)/2:roll(1)*70/100;
    return {seed,affinity,roll(2),roll(3),kind==3?55+roll(4)*45/100:roll(4),roll(5),roll(6)};
}
int petDistance(int a,int b) {
    return std::abs(a%40-b%40)+std::abs(a%roomStride/40-b%roomStride/40);
}
bool restingPlace(int kind,int object) {
    return object==100 || object==1 || object==5 || object==10 || object==50 || object==89 || object==102 ||
        ((kind==1 || kind==9) && (object==0 || object==8 || object==72));
}
qint64 hostTime() {
    const auto now=QDateTime::currentDateTime();
    return now.toMSecsSinceEpoch()+1000LL*now.offsetFromUtc();
}
}
bool LocalChannel::lookupPublicAddress(const QString& hostId) {
    if(addressLookup_) {
        auto* job=addressLookup_.data();
        addressLookup_=nullptr;
        job->deleteLater();
    }
    if(hostId.isEmpty()) return true;
    const auto* host=ownChannel(hostId);
    if(remoteMode() || !host || !host->hosting() || server_.serverAddress().isLoopback()
        || server_.serverAddress().protocol()==QAbstractSocket::IPv6Protocol) return false;
    const auto now=QDateTime::currentMSecsSinceEpoch();
    addressLookup_=new QObject(this);
    if(!cachedPublicAddress_.isEmpty() && now<publicAddressUntil_) {
        const auto address=cachedPublicAddress_;
        const auto job=addressLookup_;
        QTimer::singleShot(0,job,[this,hostId,job,address] {
            if(job!=addressLookup_) return;
            addressLookup_=nullptr; job->deleteLater();
            const auto* current=ownChannel(hostId);
            QString endpoint;
            if(current && current->hosting())
                endpoint=(address.contains(':') ? '['+address+']' : address)+':'+QString::number(current->port());
            emit publicAddressFound(hostId,endpoint);
        });
        return true;
    }
    if(!QNetworkInformation::instance()) QNetworkInformation::loadDefaultBackend();
    const auto* info=QNetworkInformation::instance();
    using Reach=QNetworkInformation::Reachability;
    if(info && info->reachability()!=Reach::Online && info->reachability()!=Reach::Unknown) {
        addressLookup_->deleteLater();addressLookup_=nullptr;
        return false;
    }
    const auto job=addressLookup_;
    fetch(job,QUrl("https://ipv4.ifconfig.me/ip"),64,[this,hostId,job](const QByteArray& response) {
        if(job!=addressLookup_) return;
        const QHostAddress ip(QString::fromLatin1(response.trimmed()));
        addressLookup_=nullptr;job->deleteLater();
        const auto* current=ownChannel(hostId);
        QString endpoint;
        if(current && current->hosting() && ip.protocol()==QAbstractSocket::IPv4Protocol && ip.isGlobal() && !localAddress(ip)) {
            const auto address=ip.toString();
            cachedPublicAddress_=address;
            publicAddressUntil_=QDateTime::currentMSecsSinceEpoch()+300000;
            endpoint=(address.contains(':') ? '['+address+']' : address)+':'+QString::number(current->port());
        }
        emit publicAddressFound(hostId,endpoint);
    },3000);
    return true;
}

qint64 LocalChannel::officeNow() const {
    if (remoteMode()) return remoteOfficeEpoch_ ? remoteOfficeEpoch_+controlClock_.elapsed() : 0;
    const auto* c=chatClient();
    return c && !c->officeRooms.isEmpty() ? c->officeEpoch+controlClock_.elapsed() : 0;
}

void LocalChannel::officeTelevision(bool visible,const QVariantList& frames) {
    // The maintenance timer starts requests. The viewport only reports demand.
    tvVisible_=visible;
    visibleFrames_.clear();
    for(const auto& frame:frames) {
        const auto value=QJsonValue::fromVariant(frame);
        if(between(value,0,int(std::size(photoset))-1)) visibleFrames_.insert(value.toInt());
    }
    if(photoJob_ && !(visible && fetchingPhoto_==photoIndex_) && !visibleFrames_.contains(fetchingPhoto_)) {
        photoJob_->deleteLater();
        photoJob_.clear();
    }
}

void LocalChannel::refreshOfficeMedia() {
    const auto now=controlClock_.elapsed();
    const auto stop=[](QPointer<QObject>& job) {
        if(job) job->deleteLater();
        job.clear();
    };
    if(officeLocalEpoch_ && std::none_of(peers_.cbegin(),peers_.cend(),[](const Peer& p){
        return p.joined && !p.office.isEmpty();
    })) officeLocalEpoch_=0;
    // All hosted rooms share a forecast. Never use an empty city for IP lookup.
    if(service_) return;
    const auto report=extensions_["officeWeather"].toObject();
    // Resolve only when due. Painting, avatars and roster updates read the last value.
    if(now>=nextWeather_ && !weatherJob_) officeCity_=zoneCity();
    const auto city=officeCity_;
    const bool weather=!city.isEmpty();
    const auto active=officeLocalEpoch_ || std::any_of(owned_.cbegin(),owned_.cend(),[](const auto& ch){
        return ch->officeLocalEpoch_!=0;
    });
    const auto age=clock_()-report["received"].toInteger(0);
    const auto cached=report["sky"].toArray();
    const auto sky=weather && report["city"]==city && age>=0 && age<21600000 && validSky(cached) ? cached : QJsonArray{};
    if(!report.isEmpty() && sky.isEmpty()) saveExtension("officeWeather",QJsonValue::Undefined);
    if(!weather && now>=nextWeather_) nextWeather_=now+3600000;
    if(!sky.isEmpty() && age<1800000 && !nextWeather_) nextWeather_=now+1800000-age;
    if(sky!=officeSky_) {
        officeSky_=sky;
        const QJsonObject change{{"sky",sky}};
        publishOffice(change);
        for(const auto& child:std::as_const(owned_)) child->publishOffice(change);
    }
    if(!weather || !active) {
        if(weatherJob_) { stop(weatherJob_); nextWeather_=0; }
    } else if(!weatherJob_ && now>=nextWeather_ && (sky.isEmpty() || age>=1800000)) {
        nextWeather_=now+3600000;
        if(!QNetworkInformation::instance()) QNetworkInformation::loadDefaultBackend();
        const auto* info=QNetworkInformation::instance();
        using Reach=QNetworkInformation::Reachability;
        const auto status=info?info->reachability():Reach::Unknown;
        if(status==Reach::Online || status==Reach::Unknown) {
            weatherJob_=new QObject(this);
            QUrl url("https://wttr.in");
            url.setPath("/"+city);
            url.setQuery("format=j1");
            fetch(weatherJob_,url,256*1024,[this,city,job=weatherJob_](const QByteArray& body){
                if(job!=weatherJob_) return;
                job->deleteLater();
                weatherJob_.clear();
                const auto sky=weatherSummary(body);
                if(!validSky(sky)) return;
                nextWeather_=controlClock_.elapsed()+1800000;
                saveExtension("officeWeather",QJsonObject{{"city",city},{"received",clock_()},{"sky",sky}});
                refreshOfficeMedia();
            });
        }
    }
    const auto* client=chatClient();
    if((!tvVisible_ && visibleFrames_.isEmpty()) || !client || client->officeRooms.isEmpty()) {
        stop(photoJob_);
        return;
    }
    if(photoJob_ || now<photoBackoff_) return;
    // A single download at a time for the fixed, bounded catalogue on this device.
    if(tvVisible_ && now>=nextPhoto_) {
        const int count=int(std::size(photoset));
        photoIndex_=(photoIndex_+1+QRandomGenerator::global()->bounded(count-int(photoIndex_>=0)))%count;
        nextPhoto_=now+1800000;
        const auto cachedPhoto=officePictures_.value(QString::number(photoIndex_)).toString();
        if(!cachedPhoto.isEmpty() && cachedPhoto!=officePhoto_) {
            officePhoto_=cachedPhoto;
            emit officePhotoChanged();
        }
    }
    auto needed=visibleFrames_;
    if(tvVisible_) needed.insert(photoIndex_);
    const auto pending=std::find_if(needed.cbegin(),needed.cend(),[&](int i) {
        return !officePictures_.contains(QString::number(i)) && now>=retryPhoto_.value(i);
    });
    if(pending==needed.cend()) return;
    const int index=*pending;
    const auto url=QUrl(QStringLiteral("https://images-assets.nasa.gov/image/%1/%1~thumb.jpg").arg(photoset[index]));
    fetchingPhoto_=index;
    photoJob_=new QObject(this);
    fetch(photoJob_,url,512*1024,[this,job=photoJob_,index](const QByteArray& bytes){
        if(job!=photoJob_) return;
        auto finish=[this,job,index](QByteArray png,const QString&) {
            if(job!=photoJob_) return;
            job->deleteLater();
            photoJob_.clear();
            if(png.isEmpty() || png.size()>1024*1024) {
                const auto retryAt=controlClock_.elapsed()+3600000;
                retryPhoto_.insert(index,retryAt);
                nextPhoto_=retryAt;
                photoBackoff_=retryAt;
                return;
            }
            photoBackoff_=0;
            if(index==photoIndex_) nextPhoto_=controlClock_.elapsed()+1800000;
            const auto uri="data:image/png;base64,"+QString::fromLatin1(png.toBase64());
            officePictures_.insert(QString::number(index),uri);
            if(index==photoIndex_) officePhoto_=uri;
            emit officePhotoChanged();
        };
        if(!bytes.startsWith("\xff\xd8\xff") || !ChatContent::prepare(bytes,job,finish)) finish({},{});
    });
}


// Only the host chooses destinations. The room snapshot, seed and clock are
// independent of who happens to have the office open or has animations enabled.
QJsonArray LocalChannel::petTrip(int index,int kind,int roomId,qint64 now,int lure,bool detour) {
    const auto& rooms=officePlan();
    const auto room=rooms.at(roomId).toObject();
    const int base=roomId*roomStride, w=room["w"].toInt(), h=room["h"].toInt();
    const auto previous=officeTrips_.at(index).toArray();
    int origin=petCell(previous,now);
    if(previous.at(0)!=kind || origin<base || origin>=base+roomStride ||
       !position(room,origin%40,origin%roomStride/40)) origin=-1;
    const auto pet=temperament(channelId(),index,kind);
    const auto epoch=quint32(now/pet.period(kind)),seed=pet.seed;
    QSet<int> busy, laps;
    int count[maxRooms]={};
    for(const auto entry:rooms)for(const auto& p:std::as_const(ownChannel(entry.toObject()["id"].toString())->peers_)) if(!p.observer && !p.office.isEmpty()) {
        const int at=p.office["room"].toInt();
        if(at<0 || at>=rooms.size())continue;
        ++count[at];
        const int cell=at*roomStride+40*p.office["y"].toInt()+p.office["x"].toInt();
        busy.insert(cell);
        if(kind==1 && origin>=0 && lure<0 && at==roomId && p.office["sit"].toBool())laps.insert(cell);
    }
    const bool social=pet.seeksCompany(kind,epoch);
    const bool retreat=(!social || kind==1) && pet.crowded(count[roomId]) && origin>=0;
    if(retreat)laps.clear();
    const auto people=busy;
    for(int i=0;i<officeTrips_.size();++i) if(i!=index) {
        const auto row=officeTrips_.at(i).toArray();
        if(!row.isEmpty()) {
            for(int cell:{petCell(row,now),row.last().toInt()}) {
                busy.insert(cell);
                laps.remove(cell);
            }
        }
    }
    QMap<int,int> objects;
    for(const auto v:room["items"].toArray()) {
        const auto item=v.toArray();
        if(!item.at(5).toInt())objects.insert(base+slot(item),item[2].toInt());
    }
    const int bait=objects.value(lure,-1);
    if(lure>=0 && (bait<99 || bait>101))return {};
    // One bounded flood fill. Furniture may be a resting place but never a shortcut.
    const auto valid=[&](int n) {
        if(n<base || n>=base+roomStride || n%40>=w || (n-base)/40>=h)return false;
        return position(room,n%40,(n-base)/40);
    };
    const RoomEdges edges(room);
    QVector<int> cells;
    QHash<int,int> parent;
    if(origin<0) {
        for(int y=0;y<h;++y)for(int x=0;x<w;++x)if(valid(base+y*40+x))cells.append(base+y*40+x);
    } else {
        cells.append(origin);
        parent.insert(origin,-1);
        for(int i=0;i<cells.size();++i) {
            const int pos=cells[i];
            if(pos!=origin && objects.contains(pos))continue;
            for(int n:{pos-1,pos+1,pos-40,pos+40}) {
                if(parent.contains(n) || (busy.contains(n) && !laps.contains(n)) || !valid(n) ||
                   edges.closed({pos%40,(pos-base)/40},{n%40,(n-base)/40}))continue;
                cells.append(n);
                parent.insert(n,pos);
            }
        }
    }
    int goal=-1, exit=-1, landing=-1, best=-1, pose=0;
    for(int n:std::as_const(cells)) {
        const int obj=objects.value(n,-1);
        if((busy.contains(n) && !laps.contains(n)) || (n==origin && lure<0))continue;
        if(lure>=0) {
            if(bait==100 ? n!=lure : (obj>=0 || petDistance(n,lure)!=1))continue;
            goal=n;pose=bait==100?1:2;break;
        }
        if(obj>=0 && !restingPlace(kind,obj) && !laps.contains(n))continue;
        if(detour) {
            const auto destination=previous.last().toInt();
            if(n==destination) {
                goal=n;pose=previous[3].toInt();best=std::numeric_limits<int>::max();break;
            }
            // If the original approach to a bowl or ball is sealed, try another side.
            if(previous[3]==2 && obj<0 && destination/roomStride==roomId && petDistance(n,destination)==2) {
                for(int target:{n-1,n+1,n-40,n+40}) {
                    const auto object=objects.value(target,-1);
                    if((object==99 || object==101) && petDistance(target,destination)==1) {
                        goal=n;pose=2;best=std::numeric_limits<int>::max()-1;break;
                    }
                }
            }
        }
        const auto bits=BotProfile::mix(seed ^ epoch ^ BotProfile::mix(quint32(n)));
        int priority=obj==100?14:obj>=0?3+pet.quiet/25:0;
        if(origin>=0 && !retreat) {
            const int distance=std::min(petDistance(n,origin),12);
            priority+=distance*(pet.curiosity-pet.attachment)/180;
        }
        if(laps.contains(n))priority=60;
        else if(retreat) {
            int distance=w+h;
            for(int person:people)if(person/roomStride==roomId)
                distance=std::min(distance,petDistance(n,person));
            priority=std::min(20,distance*2)+(obj>=0?2:0);
        } else if(social && (people.contains(n-41) || people.contains(n-39) ||
                             people.contains(n-1) || people.contains(n+1)))priority+=origin>=0?25+pet.affinity/10:5;
        if(kind==1 && (n-base)/40==1)priority+=2;
        const int score=priority*1000+int(bits%4500);
        if(score>best) {
            best=score;goal=n;
            pose=laps.contains(n) || retreat || obj==100 ||
                 ((!social || obj>=0) && int(bits%100)<pet.quiet) ? 1:0;
        }
    }
    if(origin>=0 && lure<0) {
        for(int i=0;i<rooms.size();++i) {
            const auto door=passage(rooms,roomId,i);
            if(!door)continue;
            const auto& [a,b,side]=*door;
            const auto next=rooms[i].toObject();
            const int from=base+a.x()+40*a.y(), to=i*roomStride+b.x()+40*b.y();
            if(!parent.contains(from) || objects.contains(from))continue;
            // Clear both sides of the threshold within the same trip.
            const auto furnishings=next["items"].toArray();
            const auto free=[&](int n) {
                return n/roomStride==i && position(next,n%40,n%roomStride/40) && !busy.contains(n) &&
                    std::none_of(furnishings.begin(),furnishings.end(),[&](auto v){return slot(v.toArray())==n%roomStride;});
            };
            if(!free(to))continue;
            constexpr int inward[]{-40,1,40,-1};
            const int beyond=to+inward[side];
            if(!free(beyond))continue;
            const int delta=(count[i]-count[roomId])*(social?1:-1);
            const auto dice=BotProfile::mix(seed ^ epoch ^ quint32(i));
            const int explore=std::clamp(16+(pet.curiosity-pet.attachment)/4,2,40);
            if(delta<0 || (delta==0 && (retreat || int(dice%100)>=explore)))continue;
            const int score=30000+std::min(delta,20)*1000+int(dice%1000)+(i==0?pet.attachment*10:0);
            if(score>best){best=score;goal=from;exit=to;landing=beyond;pose=0;}
        }
    }
    if(goal<0)return {};
    const int pace=(kind==4?1100:kind==3?305:445)+2*(50-pet.activity);
    QJsonArray row{kind,now,pace,pose};
    if(origin<0)row.append(goal);
    else {
        QVector<int> reverse;
        for(int n=goal;n!=-1;n=parent.value(n,-1))reverse.append(n);
        if(reverse.size()+(exit>=0?2:0)>maxSteps+1)return {};
        for(auto it=reverse.crbegin();it!=reverse.crend();++it)row.append(*it);
        if(exit>=0){row.append(exit);row.append(landing);}
    }
    return row;
}

void LocalChannel::sendPet(int index,const QJsonArray& row) {
    petReactionAt_[index]=0;
    const auto previous=officeTrips_.at(index).toArray();
    officeTrips_[index]=row;
    // Changes to the shared pet catalogue reach everyone. For a route change,
    // include observers of the old path so an animal never freezes in view.
    QSet<int> audience;
    if(!row.isEmpty() && previous.at(0)==row.at(0)) {
        const auto& rooms=officePlan();
        for(const auto& trip:{previous,row}) {
            int last=-1;
            for(int i=firstCell;i<trip.size();++i) {
                const int room=trip.at(i).toInt()/roomStride;
                if(room!=last)audience.unite(visibleRooms(rooms,room));
                last=room;
            }
        }
    }
    const QJsonObject update{{"pet",QJsonArray{index,row}}};
    publishOffice(update,audience);
    for(const auto& child:std::as_const(owned_))if(!child->peers_.isEmpty())child->publishOffice(update,audience);
}

void LocalChannel::refreshPets(qint64 now,int editedRoom) {
    if(std::none_of(officeTrips_.cbegin(),officeTrips_.cend(),[](auto v){return !v.toArray().isEmpty();}))return;
    const auto& rooms=officePlan();
    const bool edit=editedRoom>=0;
    QSet<int> people, seated;
    int count[maxRooms]={};
    QMap<int,int> objects;
    if(edit) {
        for(const auto item:rooms.at(editedRoom).toObject()["items"].toArray()) {
            const auto v=item.toArray();
            if(!v.at(5).toInt())objects.insert(editedRoom*roomStride+slot(v),v[2].toInt());
        }
    } else {
        bool watching=false;
        for(const auto entry:rooms)for(const auto& peer:std::as_const(ownChannel(entry.toObject()["id"].toString())->peers_)) {
            const auto& person=peer.office;
            if(person.isEmpty())continue;
            watching|=peer.capabilities.contains("office-pets");
            const int room=person["room"].toInt(), n=room*roomStride+40*person["y"].toInt()+person["x"].toInt();
            ++count[room];people.insert(n);
            if(person["sit"].toBool())seated.insert(n);
        }
        if(!watching)return;
    }
    for(int i=0;i<officeTrips_.size();++i) {
        const auto row=officeTrips_.at(i).toArray();
        if(row.isEmpty())continue;
        const int kind=row[0].toInt(), cell=petCell(row,now), at=cell/roomStride;
        const auto age=now-row[1].toInteger();
        const auto elapsed=age-(row.size()-firstCell-1)*row[2].toInt();
        if(edit) {
            // A colour change or an obstacle behind the animal must not restart its walk.
            bool blocked=false;
            const auto from=firstCell+std::clamp<qint64>(age/row[2].toInt(),0,row.size()-firstCell-1);
            for(auto k=from;k<row.size() && !blocked;++k) {
                const int n=row[k].toInt(), obj=objects.value(n,-1);
                if(obj>=0 && (!restingPlace(kind,obj) || (k!=from && k!=row.size()-1)))blocked=true;
            }
            if(!blocked && validTrip(row,rooms))continue;
            // A resized room may invalidate only the part already traversed.
            // Retain the timing and pose of the remaining walk for late joiners.
            if(!blocked && from>firstCell) {
                QJsonArray suffix{kind,row[1].toInteger()+(from-firstCell)*row[2].toInt(),row[2],row[3]};
                for(auto k=from;k<row.size();++k)suffix.append(row[k]);
                if(validTrip(suffix,rooms)) {
                    sendPet(i,suffix);
                    continue;
                }
            }
        } else if(age>=0) {
            if(elapsed<0)continue;
            const bool lap=kind==1 && seated.contains(cell) && row[3]==1;
            const auto pet=temperament(channelId(),i,kind);
            const auto resting=elapsed<pet.period(kind);
            if(lap && resting)continue;
            if(!people.contains(cell) && resting) {
                const bool social=pet.seeksCompany(kind,quint32(now/pet.period(kind)));
                const bool crowded=(!social || kind==1) && pet.crowded(count[at]) && row[3]!=1;
                const bool seat=kind==1 && count[at]<3 && std::any_of(seated.cbegin(),seated.cend(),
                    [at](int n){return n/roomStride==at;});
                const bool follow=social && !people.isEmpty() && std::none_of(people.cbegin(),people.cend(),
                    [cell,at](int n){return n/roomStride==at && petDistance(cell,n)<=2;});
                // A short visit should not wake the whole room. Recheck before acting.
                if(!crowded && !seat && !follow){petReactionAt_[i]=0;continue;}
                auto& due=petReactionAt_[i];
                if(!due)due=now+pet.delay();
                if(now<due)continue;
                due=now+pet.period(kind);
            }
        }
        const auto next=petTrip(i,kind,at,now,-1,edit);
        if(!next.isEmpty())sendPet(i,next);
        else if(edit || age<0)sendPet(i,petTrip(i,kind,0,now));
    }
}

void LocalChannel::syncOfficeClock() {
    const auto ms=controlClock_.elapsed(), time=hostTime();
    if(!service_ && !officeTrips_.isEmpty())refreshPets(time);
    if(ms-officeLastSync_<900000 && std::abs(time-ms-officeLocalEpoch_)<1000) return;
    officeLocalEpoch_=time-ms;
    officeLastSync_=ms;
    publishOffice({{"time",time}});
}

QJsonArray LocalChannel::officeLimits() {
    return {lastItem,lastFloor,lastWall,lastTheme};
}

QVariantMap LocalChannel::officeCatalog() const {
    return {{"layers",layers},{"seats",seats},{"supports",supports},{"limit",lastItem},
            {"maxGroup",maxGroup},{"maxItems",maxItems},{"furniturePaintCount",furniturePaintCount},
            {"labelLength",ChatHistory::maximumBoardLabel},{"penStride",ChatHistory::penStride},
            {"boardPoints",ChatHistory::maximumBoardPoints},{"strokePoints",ChatHistory::maximumStrokePoints}};
}

void LocalChannel::updateBedRest() {
    // Listen to the joined voice room even while the user is reading another chat.
    // The local office is already connected before the first voice join.
    const auto c = clients_.value(joinedHostId_.isEmpty() ? ownId() : joinedHostId_);
    const auto me = c && c->accepted ? c->officePeople.value(ownId()).toObject() : QJsonObject{};
    if (me["sit"].toBool()) {
        const auto room = c->officeRooms.at(me["room"].toInt(-1)).toObject();
        const int seat = seatKind(room, me["x"].toInt(), me["y"].toInt());
        session_.setBedRest(seat == 10 || seat == 89);
    } else session_.setBedRest(false);
}

// The owner's loopback chat can show the home office without a voice session.
// Inspecting another chat never subscribes it to a private floor plan.
LocalChannel::Client* LocalChannel::officeClient() const {
    auto* c=chatClient();
    if(!c || !c->accepted || c->officeRooms.isEmpty() || remoteMode()) return nullptr;
    if(joinedHostId_.isEmpty()) return c->id==ownId() ? c : nullptr;
    return c->voice && c->id==joinedHostId_ ? c : nullptr;
}

QVariantMap LocalChannel::office() const {
    if (remoteMode()) return remoteView_.value("office").toMap();
    const auto* c=officeClient();
    if(!c) return {};
    auto people=c->officePeople.toVariantMap();
    // Only the local host presents the permission picker. No extra presence field on the wire.
    if(const auto* host=ownChannel(c->id)) {
        for(const auto& peer:host->peers_) {
            if(peer.office.isEmpty() || !peer.officeLimits.isEmpty() || !people.contains(peer.id)) continue;
            auto person=people[peer.id].toMap();
            person.insert("readOnly",true);
            people[peer.id]=person;
        }
    }
    const auto layout=extensions_["officeView"].toObject()[c->id].toObject();
    QVariantMap view{{"host",c->id},{"owner",c->deviceId==ownId() || c->management.value("owner").toBool()},
            {"manager",c->deviceId==ownId() || c->management.value("admin").toBool()},
            {"radio",SQUADSPEAK_RADIO_ENABLED && (c->deviceId==ownId() || c->management.value("radio").toBool())},
            {"moderate",c->deviceId==ownId() || c->management.value("moderate").toBool()},
            {"south",c->south},{"sky",c->sky.toVariantList()},
            {"pictureCount",int(std::size(photoset))},
            {"sidebar",layout["sidebar"].toInt(280)},{"pinned",layout["pinned"].toBool(true)},
            {"groups",extensions_["officeGroups"].toArray().toVariantList()},
            {"rooms",c->roomView},{"layoutRevision",officeLayoutRevision_},{"people",people},
            {"roomLimit",c->extendedOffice?maxRooms:standardRooms},{"extended",c->extendedOffice}};
    // The room arrives before the host echoes our appearance. Keep the roster authoritative.
    if(!c->officePeople.value(ownId()).toObject().contains("look")) {
        const auto look=extensions_.value("officeLook").toArray();
        if(validLook(look)) view.insert("initialLook",look.toVariantList());
    }
    QVariantList species;
    for(const auto row:c->officePets)species.append(row.toArray().at(0).toInt());
    view.insert("pets",species);
    view.insert("trips",c->officePets.toVariantList());
    view.insert("partitions",c->capabilities.contains("office-partitions"));
    view.insert("doorframes",c->capabilities.contains("office-doorframes"));
    view.insert("petSupport",c->capabilities.contains("office-pets") &&
        (c->extendedOffice || std::any_of(species.cbegin(),species.cend(),[](const auto& k){return k.toInt()>0;})));
    QVariantMap external;
    const int at=c->officePeople[ownId()].toObject()["room"].toInt(-1);
    if(at>=0 && at<c->officeRooms.size())
        for(const auto value:c->officeRooms[at].toObject()["doors"].toArray()) {
            const auto d=value.toArray();
            if(d.size()==8)external.insert(d[0].toString(),portalAddress(d[5].toString(),d[6].toInt()));
        }
    if(at>=0 && at<c->officeRooms.size())
        for(const auto item:c->officeRooms[at].toObject()["items"].toArray()) {
            const auto pad=item.toArray();
            if(pad.at(2)!=106 || pad.size()!=8 || !pad[7].isArray())continue;
            const auto route=pad[7].toArray();
            external.insert(QStringLiteral("pad:%1,%2").arg(pad[0].toInt()).arg(pad[1].toInt()),
                            portalAddress(route.at(2).toString(),route.at(3).toInt()));
        }
    view.insert("externalPortals",external);
    const bool canReturn=returnJourney_.valid() && c->id==returnJourney_.destination &&
                         c->deviceId==returnJourney_.destinationDevice;
    bool paired=false;
    if(canReturn && c->deviceId==returnJourney_.device && at>=0 && at<c->officeRooms.size()) {
        for(int i=0;i<c->officeRooms.size();++i)
            if(c->officeRooms[i].toObject()["id"]==returnJourney_.host)
                paired=passage(c->officeRooms,at,i,returnJourney_.door).has_value();
    }
    view.insert("canReturn",canReturn && !paired);
    view.insert("returnName",canReturn?returnJourney_.name:QString{});
    view.insert("canReturnLobby",canReturn && portalStatus_=="failed" && portalResult_==returnJourney_.host &&
                returnJourney_.host!=returnJourney_.device && c->id!=returnJourney_.device);
    view.insert("name",c->name);
    view.insert("portalPending",pendingDoor_);
    view.insert("portalResult",portalResult_);
    const auto pending=clients_.value(pendingDoor_);
    view.insert("portalStatus",pending ? (pending->passwordRequired?QStringLiteral("password"):pending->access) : portalStatus_);
    if(c->deviceId==ownId())view.insert("city",officeCity_);
    return view;
}

QVariantList LocalChannel::officePortalTargets() const {
    const auto* c=officeClient();
    if(!c || (c->deviceId!=ownId() && !c->management.value("admin").toBool()))return {};
    QVariantList targets;
    for(const auto value:c->officeRooms) {
        const auto room=value.toObject();
        if(room["id"]!=c->id && !room.isEmpty())
            targets.append(QVariantMap{{"id",room["id"].toString()},{"name",room["name"].toString()},{"owned",true}});
    }
    if(!c->extendedOffice)return targets;
    for(auto it=savedChannels_.constBegin();it!=savedChannels_.constEnd();++it) {
        const auto t=it.value().toObject();
        const auto device=t["deviceId"].toString(it.key());
        if(it.key()==c->id || ownChannel(it.key()) || !validId(it.key()) || !validId(device) ||
           !t["protocol"].toString().isEmpty() || !validEndpointHost(t["address"].toString()) ||
           t["port"].toInt()<1 || t["port"].toInt()>65535)continue;
        targets.append(QVariantMap{{"id",it.key()},{"name",t["name"].toString()},{"owned",false},
            {"address",portalAddress(t["address"].toString(),t["port"].toInt())}});
    }
    return targets;
}

QList<QPointF> LocalChannel::officeRoute(const QJsonObject& floor,const QPointF& from,const QPointF& to) const {
    const auto cell=[](QPointF p){return QPoint(qFloor(p.x()/60),qFloor((p.y()-72)/48));};
    QList<QPointF> points;
    const auto path=walkingPath(floor,cell(from),cell(to));
    for(auto p:path)points.append(QPointF(60*p.x()+30,48*p.y()+96));
    return points;
}

bool LocalChannel::officeAction(const QString& host,const QVariantMap& action) {
    if (remoteMode()) return host==remoteView_.value("joinedHostId") &&
        remoteAction("office",{{"hostId",host},{"edit",action}});
    auto* c=officeClient();
    if(!c || c->id!=host || !c->socket || !c->capabilities.contains("office")) return false;
    auto command=QJsonObject::fromVariantMap(action);
    const auto op=command["op"].toString();
    if(op=="grant")return false;
    if(op=="pet" || op=="stroke" || op=="lure") {
        if(!c->capabilities.contains("office-pets") ||
           (op=="pet" && !c->extendedOffice && command["kind"]!=0))return false;
        if(op!="lure" && !between(command["slot"],0,petCount-1))return false;
        if(op=="pet" && (!c->officePeople[ownId()].toObject()["edit"].toBool() ||
            !between(command["kind"],0,11) || !between(command["before"],0,11)))return false;
    }
    if(op=="weather" || op=="photos")return false;
    if(command["op"]=="cancelPortal") {
        if(pendingDoor_.isEmpty())return false;
        portalResult_=pendingDoor_;portalStatus_="cancelled";
        cancelDoor();emit chatChanged();emit officeChanged();
        return true;
    }
    if(op=="returnLobby") {
        const auto journey=returnJourney_;
        if(!pendingDoor_.isEmpty() || !journey.valid() || c->id!=journey.destination ||
           c->deviceId!=journey.destinationDevice || portalStatus_!="failed" ||
           portalResult_!=journey.host || journey.host==journey.device || c->id==journey.device)
            return false;
        // The device identity is also the primary room ID. This is a new,
        // ordinary authenticated join, with no inherited room permissions.
        if(!openConnection(journey.device,journey.address,journey.port,false,false,journey.device))return false;
        pendingJourney_=journey;pendingJourney_.returning=true;pendingJourney_.door.clear();
        portalResult_=journey.device;portalStatus_="connecting";
        return true;
    }
    if(op=="cross" || op=="return" || op=="jump" || op=="enter") {
        if(!pendingDoor_.isEmpty())return false;
        if(command["op"]=="return") {
            const auto journey=returnJourney_;
            if(!journey.valid() || c->id!=journey.destination || c->deviceId!=journey.destinationDevice)
                return false;
            if(!openConnection(journey.host,journey.address,journey.port,false,false,journey.device))return false;
            pendingJourney_=journey;
            pendingJourney_.returning=true;
            portalResult_=journey.host;portalStatus_="connecting";
            return true;
        }
        const auto person=c->officePeople[ownId()].toObject();
        const int roomIndex=person["room"].toInt(-1);
        if(roomIndex<0 || roomIndex>=c->officeRooms.size())return false;
        const auto origin=c->officeRooms[roomIndex].toObject();
        QString dest;
        QJsonArray route;
        if(op=="jump" && command.contains("pad")) {
            // A pad identifies a room, never its position in the directory. A
            // locked destination can be contacted without exposing its layout.
            const auto pad=command["pad"].toArray();
            const auto external=pad.at(7).toArray();
            dest=pad.at(7).toString();
            if(!external.isEmpty()) {
                if(external.size()!=5 || !validId(external[1].toString()) ||
                   !validEndpointHost(external[2].toString()) ||
                   !QHostAddress(external[2].toString()).scopeId().isEmpty() || !between(external[3],1,65535))return false;
                dest=external[0].toString();
                route={external[1],external[2],external[3]};
            }
            if(command["room"]!=roomIndex || pad.size()!=8 || pad[2]!=106 ||
               !origin["items"].toArray().contains(pad) || command["channel"]!=dest ||
               dest==host || !validId(dest))return false;
        } else if(op=="cross") {
            dest=command["to"].toString();
            QJsonArray portal;
            for(const auto v:origin["doors"].toArray()) {
                const auto d=v.toArray();
                if(d.size()==8 && d[0]==command["doorId"] && d[1]==dest)portal=d;
            }
            if(portal.isEmpty() || dest==host || !validId(dest))return false;
            const auto entry=doorway(origin,portal[2].toInt(),portal[3].toInt());
            if(person["x"]!=entry.x() || person["y"]!=entry.y())return false;
            route={portal[4],portal[5],portal[6]};
        } else {
            const int to=command["to"].toInt(-1);
            if(command["room"]!=roomIndex || to<0 || to>=c->officeRooms.size() || to==roomIndex)return false;
            const auto next=c->officeRooms[to].toObject();
            if(op=="enter") {
                const auto edge=passage(c->officeRooms,roomIndex,to,command["doorId"].toString());
                if(!edge || person["x"]!=edge->start.x() || person["y"]!=edge->start.y())return false;
            } else if(!position(next,command["x"],command["y"]))return false;
            dest=next["id"].toString();
            if(!validId(dest) || (command.contains("channel") && command["channel"]!=dest))return false;
        }
        const auto device=route.isEmpty()?c->deviceId:route[0].toString();
        const auto address=route.isEmpty()?c->address:route[1].toString();
        const int port=route.isEmpty()?c->port:route[2].toInt();
        if(!route.isEmpty() && command["address"].toString()!=portalAddress(address,port))return false;
        DoorJourney journey;
        journey.host=c->id;journey.device=c->deviceId;journey.address=c->address;
        journey.port=c->port;journey.destination=dest;journey.destinationDevice=device;
        journey.name=c->name;journey.door=command["doorId"].toString();
        if(op=="enter" && journey.door.isEmpty()) {
            const auto child=origin["parent"]==command["to"]?origin:c->officeRooms[command["to"].toInt()].toObject();
            journey.door=treeDoor(child);
        }
        if(op=="jump" && !command.contains("pad"))journey.landing={command["x"],command["y"]};
        if(!openConnection(dest,address,port,false,false,device))return false;
        pendingJourney_=journey;
        portalResult_=dest;portalStatus_="connecting";
        return true;
    }
    if(command["op"]=="remember") {
        const auto who=c->officePeople[ownId()].toObject();
        const auto bounds=command["corner"].toArray();
        if(!who["edit"].toBool() || command["room"]!=who["room"] || bounds.size()!=4) return false;
        const auto room=c->officeRooms.at(who["room"].toInt(-1)).toObject();
        if(!position(room,bounds[0],bounds[1]) || !position(room,bounds[2],bounds[3])) return false;
        const int x=bounds[0].toInt(),y=bounds[1].toInt();
        QJsonArray group;
        for(const auto source:room["items"].toArray()) {
            auto item=source.toArray();
            if(!between(item[0],x,bounds[2].toInt()) || !between(item[1],y,bounds[3].toInt())) continue;
            if(item[2].toInt()>lastItem) return false;
            item[0]=item[0].toInt()-x;
            item[1]=item[1].toInt()-y;
            group.append(item);
        }
        if(group.isEmpty() || group.size()>maxGroup) return false;
        auto groups=extensions_["officeGroups"].toArray();
        for(int i=0;i<groups.size();++i) if(groups.at(i)==group) {groups.removeAt(i);break;}
        groups.prepend(group);
        while(groups.size()>3) groups.removeLast();
        if(!saveExtension("officeGroups",groups)) return false;
        emit officeChanged();
        return true;
    }
    if(command["op"]=="view") {
        auto prefs=extensions_["officeView"].toObject();
        auto layout=prefs[host].toObject();
        command.remove("op");
        if(command.isEmpty())return false;
        for(auto it=command.constBegin();it!=command.constEnd();++it) {
            if(it.key()=="sidebar") {
                if(!between(it.value(),256,16384))return false;
            } else if(it.key()!="pinned" || !it.value().isBool())return false;
            if(it.key()=="pinned" ? it.value().toBool() : it.value()==280)layout.remove(it.key());
            else layout.insert(it.key(),it.value());
        }
        if(layout==prefs[host].toObject())return true;
        if(layout.isEmpty())prefs.remove(host);else prefs.insert(host,layout);
        if(!saveExtension("officeView",prefs))return false;
        emit officeChanged();
        return true;
    }
    if (op=="mood" && command.contains("reaction")) {
        if (!between(command["reaction"],1,31)) return false;
        // Hosts predating reactions see an unchanged status.
        command.insert("mood",c->officePeople.value(ownId()).toObject()["mood"].toInt());
    }
    if(command["op"]=="look") {
        if(!validLook(command["look"].toArray()) || !saveExtension("officeLook",command["look"])) return false;
    }
    if(command["op"]=="move") {
        const auto frame=ChannelWire::move(command);
        if(frame.isEmpty()) {
            if(c->id==chatHostId_) emit officeRejected();
            return true;
        }
        return writeEncodedMessage(c->socket,frame);
    }
    // A group is one atomic edit. Configured devices include a destination and a label.
    constexpr int itemBytes=1024;
    const int budget=(op=="ink" || op=="previewInk") ? 96+7*ChatHistory::maximumStrokePoints :
        op=="group" ? maxGroup*itemBytes : itemBytes;
    if(QJsonDocument(command).toJson(QJsonDocument::Compact).size()>budget) return false;
    return writeMessage(c->socket,{{"type","office"},{"action",command}});
}

QVariantList LocalChannel::reactionOrder() const {
    QVariantList ids;
    for (const auto value : extensions_.value("reactionCounts").toArray()) {
        const int id = value.toArray().at(0).toInt();
        if (id > 0 && id <= 31 && !ids.contains(id)) ids.append(id);
    }
    return ids;
}

bool LocalChannel::reactInOffice(const QString& host, int emoji) {
    if (emoji<1 || emoji>31 || !officeAction(host,{{"op","mood"},{"reaction",emoji}})) return false;
    // Private to the initiating device, including while controlling a remote session.
    // Keep only counts. Inserting before equal counts makes the latest tap win ties.
    auto counts=extensions_.value("reactionCounts").toArray();
    int count=1;
    int previous=-1;
    for (int i=0;i<counts.size();++i) {
        const auto row=counts.at(i).toArray();
        if (row.at(0)==emoji) {
            count=1+std::clamp(row.at(1).toInt(),0,999999999);
            previous=i;
            counts.removeAt(i);
            break;
        }
    }
    int index=0;
    while (index<counts.size() && counts.at(index).toArray().at(1).toInt()>count) ++index;
    counts.insert(index,QJsonArray{emoji,count});
    if (saveExtension("reactionCounts",counts) && index!=previous) emit reactionOrderChanged();
    return true;
}

// Each connection already belongs to one channel. A slow client gets the
// latest positions once, without replaying intermediate frames.
void LocalChannel::sendOfficePositions(RoomSocket* refresh) {
    // Finish iterating before a write can synchronously close a peer.
    QList<QJsonArray> batches;
    for(auto& peer:peers_) {
        if(peer.office.isEmpty() || !peer.joined || peer.observer || peer.controller)continue;
        if(!refresh && !std::exchange(peer.officeMoved,false))continue;
        const auto& p=peer.office;
        if(batches.isEmpty() || batches.last().size()==ChannelWire::maxMoves)batches.append(QJsonArray{});
        batches.last().append(QJsonArray{peer.officeHandle,p["x"],p["y"],int(p["sit"].toBool())});
    }
    for(const auto& moves:std::as_const(batches)) {
        if(!refresh)publishOffice({{"moves",moves}});
        else if(!peers_.contains(refresh) || !writeEncodedMessage(refresh,ChannelWire::positions(moves)))break;
    }
}

static bool visibleRoute(const QJsonArray& row,quint32 access) {
    // A pet path can reveal both thresholds and the interior of a private room.
    for(int i=firstCell;i<row.size();++i)
        if(!(access & (quint32(1) << (row[i].toInt()/roomStride))))return false;
    return true;
}

void LocalChannel::publishOffice(const QJsonObject& data,const QSet<int>& audience) {
    auto packet=data;
    packet.insert("type","office");
    const bool ink=history_ && data.contains("ink");
    const auto now=ink ? clock_() : 0;
    QByteArray withUndo;
    const auto encoded=data.contains("moves") ? ChannelWire::positions(data["moves"].toArray())
                                               : QJsonDocument(packet).toJson(QJsonDocument::Compact);
    for(auto* s:peers_.keys()) {
        const auto it=peers_.constFind(s);
        if(it==peers_.cend() || !it->joined || it->controller || !it->officeHandle || !it->capabilities.contains("office") ||
           (!audience.isEmpty() && !audience.contains(it->office["room"].toInt(-1))) ||
           ((data.contains("pet") || data.contains("touch")) && !it->capabilities.contains("office-pets")) ||
           (data.contains("touch") && it->office["room"]!=data["touch"].toArray().at(2)))continue;
        if(it->observer && data["id"]==it->id) continue;
        if(data.contains("preview") && it->officeHandle==data["preview"].toInt()) continue;
        if(data.contains("pet")) {
            const auto update=data["pet"].toArray();
            if(!visibleRoute(update.at(1).toArray(),it->officeAccess)) {
                writeMessage(s,{{"type","office"},{"pet",QJsonArray{update[0],QJsonArray{}}}});
                continue;
            }
        }
        if(data.contains("moves") && deferMotion(s)) {
            peers_[s].pendingPositions=true;
            continue;
        }
        // Undo permission is personal. Only a temporary session handle accompanies live ink.
        if(ink && history_->mayUndo(it->id,now)) {
            if(withUndo.isEmpty()) {
                packet.insert("mayUndo",true);
                withUndo=QJsonDocument(packet).toJson(QJsonDocument::Compact);
            }
            writeEncodedMessage(s,withUndo);
        } else writeEncodedMessage(s,encoded);
    }
}

// Do not distribute changes to grants to unaffected connections.
void LocalChannel::refreshOfficeAccess() {
    auto* host=service_?service_:this;
    if(host->officePlan_.isEmpty())return;
    const auto plan=host->officePlan_;
    for(const auto item:plan) {
        auto* room=host->ownChannel(item.toObject()["id"].toString());
        if(!room || room==this)continue;
        for(auto* socket:room->peers_.keys())room->sendPlan(socket,{},true);
    }
}

// A plan is sent contiguously on the ordered stream, before any moves or edits.
// Bound both the in-flight allocation and the number of frames per update.
static constexpr qsizetype partHeader = 1 + 2 * sizeof(quint32);
static constexpr qsizetype maxPlanParts = 3;

bool LocalChannel::sendPlan(RoomSocket* socket,QJsonObject envelope,bool accessChange) {
    auto it=peers_.find(socket);
    if(it==peers_.end() || !it->joined || !it->officeHandle || it->controller ||
       it->office.isEmpty() || !it->capabilities.contains("office"))return false;
    auto* source=service_?service_:this;
    const int at=it->office["room"].toInt();
    const auto& rooms=officePlan();
    static_assert(maxRooms<=32);
    const bool owner=ownsRooms(it->id);
    quint32 access=0;
    for(int i=0;i<rooms.size();++i) {
        const auto* target=source->ownChannel(rooms[i].toObject()["id"].toString());
        // A stored approval alone never authenticates a password. Reveal
        // protected interiors only on their own admitted connection.
        if(owner || i==at || (target && target->managesRooms(it->id)) || (target && !target->passwordProtected() &&
           (target->hostOnly_ || target->approved_.contains(it->id)) &&
           !target->security_.value("blocked").toObject().contains(it->id)))access|=quint32(1)<<i;
    }
    if(accessChange && it->officeAccess==access)return true;
    it->officeAccess=access;
    const auto admitted=[access](int i){return i>=0 && (access & (quint32(1)<<i));};
    auto projection=rooms;
    const auto visible=visibleRooms(rooms,at);
    int previews=0;
    for(int i=0;i<rooms.size();++i) {
        auto r=rooms[i].toObject();
        if(!admitted(i)) {
            // Stable slots are shared with movements and pet routes. A locked
            // neighbour exposes just the local threshold and public directory entry.
            const auto edge=passage(rooms,at,i);
            QString id;
            if(edge) {
                const auto here=rooms[at].toObject();
                if(here["parent"]==i || r["parent"]==at)id=treeDoor(here["parent"]==i?here:r);
                else for(const auto value:here["doors"].toArray()) {
                    const auto d=value.toArray();
                    if(pairedDoor(d) && d[1]==r["id"]) {id=d[0].toString();break;}
                }
            }
            projection[i]=edge?QJsonObject{{"id",r["id"]},{"name",r["name"]},
                {"gate",QJsonArray{edge->side,edge->side%2?edge->start.y():edge->start.x(),id}}}:QJsonObject{};
            continue;
        }
        if(!it->capabilities.contains("office-partitions"))r.remove("partitions");
        if(!it->capabilities.contains("office-doorframes") && r.contains("walls")) {
            auto walls=r["walls"].toString();
            for(int j=int(walls.size())-4;j>=0;j-=4)if(walls[j+3]=='7')walls.remove(j,4);
            if(walls.isEmpty())r.remove("walls");else r.insert("walls",walls);
        }
        if(r["parent"]!=-1 && !admitted(r["parent"].toInt())) {
            r["parent"]=-1;r["door"]=-1;r.remove("side");r.remove("back");
        }
        if(i==at && r.contains("doors")) {
            auto list=r["doors"].toArray();
            for(int n=0;n<list.size();++n) {
                auto d=list[n].toArray();
                if(!pairedDoor(d))continue;
                for(int j=0;j<rooms.size();++j)
                    if(rooms[j].toObject()["id"]==d[1] && !admitted(j)) {while(d.size()>4)d.removeLast();list[n]=d;break;}
            }
            r.insert("doors",list);
        }
        if(i==at && history_ && hasBoard(r["items"].toArray())) {
            const auto now=clock_();
            const auto ink=history_->boardPoints(now);
            if(!ink.isEmpty()) r.insert("ink",ink);
            if(history_->mayUndo(it->id,now)) r.insert("mayUndo",true);
        }
        if(i!=at) {
            r.remove("doors");
            r.remove("ink");
            if(!visible.contains(i) || ++previews>5) {
                r.insert("items",QJsonArray{});
                r.remove("walls");
                r.remove("partitions");
            }
            else {
                // A server invitation belongs only to occupants of this room.
                auto items=r["items"].toArray();
                for(int n=int(items.size())-1;n>=0;--n)
                    if(items.at(n).toArray().at(2)==105 || items.at(n).toArray().at(2)==106)items.removeAt(n);
                r.insert("items",items);
            }
        }
        projection[i]=r;
    }
    if(it->capabilities.contains("office-pets") && !source->officeTrips_.isEmpty()) {
        auto trips=source->officeTrips_;
        bool any=false;
        for(int i=0;i<trips.size();++i) {
            const auto route=trips.at(i).toArray();
            if(!visibleRoute(route,access))trips[i]=QJsonArray{};
            else any|=!route.isEmpty();
        }
        if(any)envelope.insert("pets",trips);
    }
    envelope.insert("type","office");
    envelope.insert("extended",session_.supporterEnabled());
    envelope.insert("rooms",projection);
    const auto bytes=QJsonDocument(envelope).toJson(QJsonDocument::Compact);
    if(bytes.size()<=maximumFrame) return writeEncodedMessage(socket,bytes);
    constexpr auto capacity=maximumFrame-partHeader;
    if(!it->capabilities.contains("office-plan-parts") || bytes.size()>maxPlanParts*capacity) {
        // Keep chat and voice usable even if this peer cannot display the plan.
        it->capabilities.remove("office");
        it->capabilities.remove("office-pets");
        it->officeLimits={};
        it->office.insert("edit",false);
        const QJsonObject visitor{{"id",it->id},{"handle",it->officeHandle},{"person",it->office}};
        if(writeMessage(socket,{{"type","office"},{"denied",true}}))publishOffice(visitor);
        return false;
    }
    std::vector<QByteArray> parts;
    for(qsizetype offset=0;offset<bytes.size();offset+=capacity) {
        QByteArray part(partHeader,char(ChannelWire::PlanPart));
        qToBigEndian<quint32>(bytes.size(),part.data()+1);
        qToBigEndian<quint32>(offset,part.data()+5);
        part.append(bytes.constData()+offset,std::min(capacity,bytes.size()-offset));
        parts.push_back(std::move(part));
    }
    return socket->send(parts);
}

bool LocalChannel::receivePlanPart(Client& c,const QByteArray& body) {
    if(!c.socket || !c.accepted || !c.capabilities.contains("office") || !c.capabilities.contains("office-plan-parts") ||
       body.size()<=partHeader || quint8(body.front())!=ChannelWire::PlanPart) return false;
    const qsizetype total=qFromBigEndian<quint32>(body.constData()+1);
    const qsizetype offset=qFromBigEndian<quint32>(body.constData()+5);
    constexpr auto capacity=maximumFrame-partHeader;
    const auto expected = c.socket->expectedTransfer();
    if(total<=maximumFrame || total>maxPlanParts*capacity || (expected && total!=expected) ||
       offset!=c.planBuffer.size() || body.size()-partHeader!=std::min(capacity,total-offset))return false;
    c.planBuffer.append(body.constData()+partHeader,body.size()-partHeader);
    if(c.planBuffer.size()<total) {
        c.socket->expectTransfer(total);
        return true;
    }
    c.socket->expectTransfer(0);
    const auto plan=QJsonDocument::fromJson(std::exchange(c.planBuffer,{})).object();
    if(plan["type"]!="office" || !plan["rooms"].isArray() || plan.contains("action") || plan.contains("moves"))return false;
    clientMessage(c,plan);
    return true;
}

void LocalChannel::rebuildPlan(bool removed) {
    if(service_)return service_->rebuildPlan(removed);
    if(officePlan_.isEmpty())return;
    officePlan_={};
    const auto& rooms=officePlan();
    if(rooms.isEmpty())return;
    // A snapshot must never contain a path through an obsolete doorway.
    // Keep unaffected walks and timestamps intact on edits.
    const auto now=hostTime();
    for(int i=0;i<officeTrips_.size();++i) {
        const auto trip=officeTrips_.at(i).toArray();
        if(trip.isEmpty() || (!removed && validTrip(trip,rooms)))continue;
        const int room=removed?0:petCell(trip,now)/roomStride;
        if(removed)officeTrips_[i]=QJsonArray{};
        officeTrips_[i]=petTrip(i,trip[0].toInt(),room,now,-1,!removed);
    }
    for(int index=0;index<rooms.size();++index) {
        auto* channel=ownChannel(rooms[index].toObject()["id"].toString());
        for(auto* socket:channel->peers_.keys()) {
            auto it=channel->peers_.find(socket);
            if(it==channel->peers_.end() || it->office.isEmpty() || !it->joined || !it->officeHandle)continue;
            it->office.insert("room",index);
            channel->sendPlan(socket,{});
        }
    }
}

void LocalChannel::openOffice(RoomSocket* socket) {
    auto& p=peers_[socket];
    // Only the authenticated local owner may receive the plan in chat-only
    // mode. Keep this seat private until they explicitly join voice.
    if(p.observer && (service_ || hostOnly_ || p.id!=ownId() || !socket->peerAddress().isLoopback()
                      || p.officeLimits.isEmpty())) {p.office={};return;}
    const bool interactive=p.capabilities.contains("office");
    const auto& rooms=officePlan();
    if(rooms.isEmpty()){p.office={};return;}
    const auto* host=service_?service_:this;
    const int at=service_?host->ownedIds_.indexOf(channelId())+1:0;
    const auto room=rooms[at].toObject();
    const auto doorTarget=p.office["doorTarget"].toString();
    const auto arrivalDoor=p.office["arrivalDoor"].toString();
    // Prefer unoccupied floor, then space for labels. In a full room
    // share the least populated cell. Door arrivals still take precedence.
    const int width=room["w"].toInt(),height=room["h"].toInt();
    QVector<int> people(width*height);
    for(const auto& other:std::as_const(peers_)) {
        const auto& spot=other.office;
        if(&other!=&p && spot["room"]==at && position(room,spot["x"],spot["y"]))
            ++people[spot["y"].toInt()*width+spot["x"].toInt()];
    }
    QVector<bool> furnished(width*height);
    for(const auto value:room["items"].toArray()) {
        const auto item=value.toArray();
        if(item.at(5)==0 && position(room,item.at(0),item.at(1)))
            furnished[item[1].toInt()*width+item[0].toInt()]=true;
    }
    int x=width/2,y=height/2;
    auto best=std::tuple{std::numeric_limits<int>::max(),true,true,true,0};
    for(int row=0;row<height;++row) for(int col=0;col<width;++col) {
        if(!position(room,col,row)) continue;
        const int cell=row*width+col,dx=std::abs(col-width/2),dy=std::abs(row-height/2);
        const auto rank=std::tuple{people[cell],furnished[cell],dy%2!=0,dx%3!=0,3*dy+dx};
        if(rank<best) {best=rank;x=col;y=row;}
    }
    if(!doorTarget.isEmpty()) {
        const auto point=p.office["landing"].toArray();
        if(position(room,point.at(0),point.at(1))) {
            x=point[0].toInt();y=point[1].toInt();
        } else {
            // A first visit can use a unique reciprocal external door. Never
            // guess between duplicates or replace a missing remembered entrance.
            std::optional<QPoint> entry;
            for (const auto value:room["doors"].toArray()) {
                const auto d=value.toArray();
                if (d.size()!=8 || d[1]!=doorTarget || (!arrivalDoor.isEmpty() && d[0]!=arrivalDoor)) continue;
                if (entry) {entry.reset();break;}
                entry=doorway(room,d[2].toInt(),d[3].toInt());
            }
            if (!entry && !arrivalDoor.isEmpty()) {
                for (int i=0;i<rooms.size();++i) if (rooms[i].toObject()["id"]==doorTarget) {
                    if (const auto back=passage(rooms,at,i,arrivalDoor)) entry=back->start;
                    break;
                }
            }
            if (entry) {x=entry->x();y=entry->y();}
        }
    }
    p.office={{"room",at},{"x",x},{"y",y},{"edit",interactive && roomPermission(p.id,"build")}};
    // A handle belongs to this live roster only. On wrap skip every occupied
    // slot. TCP orders a removal before any subsequent reuse of that slot.
    static_assert(maximumRosterPeers < 65535);
    if(!p.officeHandle) {
        do { if(!++nextOfficeHandle_) ++nextOfficeHandle_; }
        while(std::any_of(peers_.cbegin(),peers_.cend(),[this](const Peer& peer) {
            return peer.officeHandle==nextOfficeHandle_;
        }));
        p.officeHandle=nextOfficeHandle_;
    }
    const auto handle=p.officeHandle;
    if(!interactive) {
        publishOffice({{"id",p.id},{"handle",handle},{"person",p.office}});
        return;
    }
    const auto id=p.id;
    const auto person=p.office;
    const qint64 time=hostTime();
    if(!officeLocalEpoch_) {
        officeLastSync_=controlClock_.elapsed();
        officeLocalEpoch_=time-officeLastSync_;
    }
    auto* source=service_?service_:this;
    // Send the initial snapshot before any media delta to a newly joined client.
    const auto zone=QTimeZone::systemTimeZoneId();
    const bool south=zone.startsWith("Australia/") || zone=="Pacific/Auckland" || zone=="America/Sao_Paulo" ||
        zone.startsWith("America/Argentina/") || zone=="America/Santiago" || zone=="Africa/Johannesburg";
    if(!source->officeLocalEpoch_)source->officeLocalEpoch_=time-source->controlClock_.elapsed();
    if(p.capabilities.contains("office-pets") && source->officeTrips_.isEmpty()) {
        source->officeTrips_=emptyTrips(petCount);
        const auto saved=source->extensions_.value("officePets").toArray();
        for(int i=0;i<petCount;++i)if(between(saved.at(i),1,11))
            source->officeTrips_[i]=source->petTrip(i,saved.at(i).toInt(),0,time);
    }
    if(!sendPlan(socket,{{"time",time},{"south",south},{"sky",source->officeSky_}}))return;
    for(auto* other:peers_.keys()) {
        auto it=peers_.constFind(other);
        if(it!=peers_.cend() && other!=socket && it->joined && !it->observer && !it->office.isEmpty())
            if(!writeMessage(socket,{{"type","office"},{"id",it->id},{"handle",it->officeHandle},{"person",it->office}})) return;
    }
    if(peers_.value(socket).observer)
        writeMessage(socket,{{"type","office"},{"id",id},{"handle",handle},{"person",person}});
    else publishOffice({{"id",id},{"handle",handle},{"person",person}});
    source->refreshOfficeMedia();
}

void LocalChannel::refreshBoard() {
    // Undo and independent expiry can remove a stroke in the middle.
    // Append is the frequent operation and carries only the new points.
    for(const auto& peer:std::as_const(peers_)) {
        if(peer.office.isEmpty() || !peer.joined || !peer.officeHandle || peer.controller) continue;
        const int at=peer.office["room"].toInt(-1);
        const auto room=officePlan().at(at).toObject();
        if(room["id"]==channelId() && hasBoard(room["items"].toArray()))
            publishOffice({{"index",at},{"ink",history_->boardPoints(clock_())},{"replace",true}},{at});
        break;
    }
}

bool LocalChannel::editOffice(RoomSocket* socket,const QJsonObject& a) {
    auto& p=peers_[socket];
    if(!p.joined || !p.officeHandle || p.controller || p.office.isEmpty() || a.size()>10) return false;
    const auto now=controlClock_.elapsed();
    if(now-p.officeWindow>=1000) {p.officeWindow=now; p.officeRequests=p.officeEdits=0;}
    if(++p.officeRequests>24) return false;
    const auto op=a["op"].toString();
    auto* host=service_?service_:this;
    auto rooms=officePlan();
    const int at=p.office["room"].toInt();
    auto room=rooms.at(at).toObject();
    const int limit=p.officeLimits.at(0).toInt(-1);
    if(room["id"]!=channelId())return false;
    if(op=="pet" || op=="stroke" || op=="lure") {
        if(!p.capabilities.contains("office-pets") || a["room"]!=at || host->officeTrips_.size()!=petCount)return false;
        const auto stamp=hostTime();
        if(op=="lure") {
            if(limit<99 || !position(room,a["x"],a["y"]))return false;
            if(now<p.nextLure)return true;
            p.nextLure=now+2000;
            const int target=at*roomStride+a["x"].toInt()+40*a["y"].toInt();
            for(int i=0;i<petCount;++i) {
                const auto row=host->officeTrips_.at(i).toArray();
                if(row.isEmpty() || row.last().toInt()/roomStride!=at ||
                   stamp<row[1].toInteger()+(row.size()-firstCell-1)*row[2].toInt())continue;
                const auto trip=host->petTrip(i,row[0].toInt(),at,stamp,target);
                if(trip.isEmpty())continue;
                host->sendPet(i,trip);
                return true;
            }
            return false;
        }
        if(!between(a["slot"],0,petCount-1))return false;
        const int index=a["slot"].toInt();
        const auto current=host->officeTrips_.at(index).toArray();
        if(op=="stroke") {
            if(current.isEmpty() || petCell(current,stamp)/roomStride!=at)return false;
            if(now<p.nextStroke || now<host->nextPetStroke_[index])return true;
            p.nextStroke=now+1500;
            host->nextPetStroke_[index]=now+1500;
            publishOffice({{"touch",QJsonArray{index,p.id,at}}});
            return true;
        }
        if(!p.office["edit"].toBool() || limit<0 ||
           !between(a["kind"],0,11) || !between(a["before"],0,11))return false;
        const int kind=a["kind"].toInt(), prior=current.at(0).toInt();
        if(kind && !session_.supporterEnabled())return false;
        if(kind==prior)return true;
        if(a["before"]!=prior || ++p.officeEdits>5)return false;
        const auto next=kind?host->petTrip(index,kind,at,stamp):QJsonArray{};
        if(kind && next.isEmpty())return false;
        QJsonArray saved;
        for(int i=0;i<petCount;++i)saved.append(i==index?kind:host->officeTrips_.at(i).toArray().at(0).toInt());
        if(!host->saveExtension("officePets",saved))return false;
        host->nextPetStroke_[index]=0;
        host->sendPet(index,next);
        return true;
    }
    if (op=="mood" && a.contains("reaction")) {
        if (!between(a["reaction"],1,31)) return false;
        // A live annotation on a normal person update. Never enters a join snapshot.
        const QJsonObject event{{"id",p.id},{"person",p.office},{"reaction",a["reaction"]}};
        if (p.observer) {
            auto local=event;
            local.insert("type","office");
            return writeMessage(socket,local);
        }
        publishOffice(event,{at});
        return true;
    }
    if(op=="look" && validLook(a["look"].toArray())) p.office.insert("look",a["look"]);
    else if(op=="mood" && between(a["mood"],0,31)) p.office.insert("mood",a["mood"]);
    else if(a["room"]!=at) return false;
    else if(op=="ink" || op=="undoInk" || op=="previewInk" || op=="eraseInk") {
        if(!history_ || limit<51 || !hasBoard(room["items"].toArray())) return false;
        if(op=="previewInk") {
            const int offset=a["offset"].toInt(-1);
            const auto points=a["points"].toArray();
            if(!a["points"].isArray() || !ChatHistory::validBoardChunk(points,offset)) return false;
            // Only already connected viewers need the pen tip. Never persist an unfinished stroke.
            publishOffice({{"preview",p.officeHandle},{"offset",offset},{"points",points}},{at});
            return true;
        }
        try {
            const auto receipt=clock_();
            if(history_->expireBoard(receipt)) refreshBoard();
            if(op=="eraseInk") {
                if(!between(a["x"],0,400) || !between(a["y"],0,260) ||
                   !between(a["fromX"],0,400) || !between(a["fromY"],0,260)) return false;
                const QLineF sweep(a["fromX"].toInt(),a["fromY"].toInt(),a["x"].toInt(),a["y"].toInt());
                if(!history_->eraseStroke(p.id,managesRooms(p.id),sweep)) return true;
            } else if(op=="undoInk") {
                if(!history_->undoStroke(p.id)) return false;
            } else {
                if(!a["points"].isArray()) return false;
                const auto points=a["points"].toArray();
                if(!points.isEmpty()) {
                    if(!history_->drawStroke(p.id,points,receipt,messageLifetimeDays()*ChatHistory::lifetime)) {
                        publishOffice({{"preview",p.officeHandle},{"offset",0},{"points",QJsonArray{}}},{at});
                        return false;
                    }
                    publishOffice({{"index",at},{"ink",points},{"writer",p.officeHandle}},{at});
                    return true;
                }
                if(!managesRooms(p.id) || !history_->clearBoard()) return false;
            }
            refreshBoard();
            return true;
        } catch(const std::exception& error) {
            chatError_=QString::fromUtf8(error.what());
            emit chatChanged();
            return false;
        }
    }
    else if(op=="move" && position(room,a["x"],a["y"])) {
        if(room.contains("partitions") && walkingPath(room,{p.office["x"].toInt(),p.office["y"].toInt()},
                {a["x"].toInt(),a["y"].toInt()}).isEmpty())return false;
        const bool sit=a["sit"].toBool();
        if(a.contains("sit") && !a["sit"].isBool()) return false;
        if(sit) {
            if(!seatKind(room,a["x"].toInt(),a["y"].toInt(),limit)) return false;
            for(const auto& other:std::as_const(peers_))
                if(!other.observer && other.id!=p.id && other.office["room"]==at && other.office["x"]==a["x"]
                   && other.office["y"]==a["y"] && other.office["sit"]==true) return false;
        }
        const bool moved=p.office["x"]!=a["x"] || p.office["y"]!=a["y"] || sit!=p.office["sit"].toBool();
        const bool changedSeat=sit || p.office["sit"].toBool();
        p.office.insert("x",a["x"]); p.office.insert("y",a["y"]);
        if(sit) p.office.insert("sit",true); else p.office.remove("sit");
        if(moved) markActive(p);
        if(p.observer) return writeMessage(socket,{{"type","office"},{"id",p.id},{"person",p.office}});
        p.officeMoved=true;
        if(changedSeat)sendOfficePositions();
        else if(!snapshotTimer_.isActive())snapshotTimer_.start();
        return true;
    } else {
        // Painting and placing now commit on each tap. They share the request
        // budget above. Structural changes have a separate, tighter limit.
        const bool brush = op=="tile" || op=="wall" || op=="place" || op=="erase" || op=="group";
        if(!p.office["edit"].toBool() || limit<0 || (!brush && ++p.officeEdits>5))return false;
        if(rooms.size()>host->ownedChannelLimit() && op!="erase" && op!="unlink")return false;
        // Extra doors are stored at both ends. Commit both layouts together.
        const auto selected=a["doorId"].toString();
        auto doorIndex=[](const QJsonObject& r,const QString& id) {
            const auto list=r["doors"].toArray();
            for(int i=0;i<list.size();++i)if(list[i].toArray()[0]==id)return i;
            return -1;
        };
        auto roomIndex=[&](const QString& id) {
            for(int i=0;i<rooms.size();++i)if(rooms[i].toObject()["id"]==id)return i;
            return -1;
        };
        auto updateDoor=[&](int index,int slot,const QJsonArray& door) {
            auto r=rooms[index].toObject();auto list=r["doors"].toArray();
            if(slot<0)list.append(door);else list[slot]=door;
            if(list.isEmpty())r.remove("doors");else r.insert("doors",list);
            rooms[index]=r;
        };
        auto removeDoor=[&](int index,int slot) {
            auto r=rooms[index].toObject();auto list=r["doors"].toArray();
            list.removeAt(slot);
            if(list.isEmpty())r.remove("doors");else r.insert("doors",list);
            rooms[index]=r;
        };
        if(a.contains("entry") && !between(a["entry"],0,lastDoorStyle))return false;
        auto setDoorStyle=[&](QJsonArray& d) {
            if(!a.contains("entry"))return;
            if(d.size()==6)d.removeLast();
            if(a["entry"].toInt())d.append(a["entry"]);
        };
        auto applyEntry=[&](QJsonObject& link) {
            if(!a.contains("entry"))return;
            auto style=link["style"].toArray();
            if(style.isEmpty())style=QJsonArray{0,0,0,0};
            style[3]=a["entry"];
            link.insert("style",style);
        };
        // An unlinked frame is a wall treatment. Move the linked opening
        // without leaving a second, disconnected door at its old position.
        auto clearFrame=[&](int index,int side,int offset) {
            auto original=rooms[index].toObject();
            auto walls=original["walls"].toString();
            if(walls.isEmpty())return false;
            const auto point=doorway(original,side,offset);
            const int pos=wallRecord(walls,wallKey(point.x(),point.y(),side));
            if(pos<0 || walls[pos+3]!='7')return false;
            walls.remove(pos,4);
            if(walls.isEmpty())original.remove("walls");else original.insert("walls",walls);
            rooms[index]=original;
            return true;
        };
        if(op=="shift" && !selected.isEmpty() && !selected.startsWith("tree:")) {
            if(!managesRooms(p.id) || a["room"]!=at || !between(a["side"],0,3) ||
               !between(a["door"],1,room[a["side"].toInt()%2?"h":"w"].toInt()-2))return false;
            const int slot=doorIndex(room,selected);
            if(slot<0)return false;
            auto list=room["doors"].toArray();auto d=list[slot].toArray();
            const int side=a["side"].toInt();
            int target=-1;
            clearFrame(at,d[2].toInt(),d[3].toInt());
            d[2]=side;d[3]=a["door"];
            if(pairedDoor(d)) {
                target=roomIndex(d[1].toString());
                if(target<0 || !a["back"].isDouble())return false;
                const auto other=rooms[target].toObject();
                const int reverse=doorIndex(other,selected);
                if(reverse<0)return false;
                const auto old=other["doors"].toArray()[reverse].toArray();
                clearFrame(target,old[2].toInt(),old[3].toInt());
                d[4]=a["back"];
                setDoorStyle(d);
                updateDoor(target,reverse,reverseDoor(d,room["id"]));
            }
            updateDoor(at,slot,d);
            if(!validRooms(rooms) || !storeRooms(rooms,at,target))return false;
            host->rebuildPlan();return true;
        }
        if(op=="unlink" && !selected.isEmpty() &&
           !selected.startsWith("tree:")) {
            if(!managesRooms(p.id))return false;
            const int slot=doorIndex(room,selected);
            if(slot<0)return false;
            const auto d=room["doors"].toArray()[slot].toArray();
            int target=-1;
            if(pairedDoor(d)) {
                target=roomIndex(d[1].toString());
                if(target<0)return false;
                const int reverse=doorIndex(rooms[target].toObject(),selected);
                if(reverse<0)return false;
                removeDoor(target,reverse);
            }
            removeDoor(at,slot);
            if(!validRooms(rooms) || !storeRooms(rooms,at,target))return false;
            host->rebuildPlan();return true;
        }
        if(op=="shift") {
            if(a["room"]!=at || !managesRooms(p.id) || !validId(a["to"].toString()) || !between(a["side"],0,3) ||
               !between(a["door"],1,room[a["side"].toInt()%2?"h":"w"].toInt()-2))return false;
            const int side=a["side"].toInt();
            if(!a.contains("back"))return false;
            const int target=host->ownedIds_.indexOf(a["to"].toString())+1;
            if((target==0 && a["to"]!=host->ownId()) || !passage(rooms,at,target,selected))return false;
            const bool reverse=room["parent"]==target;
            const int child=reverse?at:target;
            auto link=rooms[child].toObject();
            if(!selected.isEmpty() && selected!=treeDoor(link))return false;
            const int parent=link["parent"].toInt(), previousSide=link["side"].toInt();
            const bool parentChanged=clearFrame(parent,previousSide,link["door"].toInt());
            if(clearFrame(child,(previousSide+2)%4,link["back"].toInt(-1)))link=rooms[child].toObject();
            link.insert("side",reverse?(side+2)%4:side);
            link.insert("door",reverse?a["back"]:a["door"]);
            link.insert("back",reverse?a["door"]:a["back"]);
            applyEntry(link);
            rooms[child]=link;
            if(!validRooms(rooms) || !storeRooms(rooms,child,parentChanged?parent:-1))return false;
            host->rebuildPlan();
            return true;
        }
        if(op=="link" || op=="unlink") {
            if(!managesRooms(p.id) || !validId(a["to"].toString()))return false;
            const int target=host->ownedIds_.indexOf(a["to"].toString())+1;
            if(target==0 && a["to"]!=host->ownId())return false;
            auto next=rooms[target].toObject();
            if(op=="link" && (next["parent"]!=-1 || passage(rooms,at,target).has_value() ||
                              target==at || [&] {
                    int ancestor=at;
                    for(int n=0;n<rooms.size() && ancestor>=0;++n) {
                        if(ancestor==target)return true;
                        ancestor=rooms[ancestor].toObject()["parent"].toInt(-1);
                    }
                    return false;
                }())) {
                if(target==at || !between(a["side"],0,3))return false;
                const int side=a["side"].toInt();
                const QString id=QUuid::createUuid().toString(QUuid::Id128);
                const int span=next[side%2?"h":"w"].toInt(), middle=span/2;
                for(int distance=0;distance<span;++distance)for(const int sign:{1,-1}) {
                    const int back=middle+distance*sign;
                    if(back<1 || back>=span-1 || (a.contains("back") && a["back"]!=back))continue;
                    const auto prior=rooms;
                    QJsonArray d{id,next["id"],side,a["door"],back};
                    setDoorStyle(d);
                    updateDoor(at,-1,d);
                    updateDoor(target,-1,reverseDoor(d,room["id"]));
                    if(validRooms(rooms)) {
                        if(!storeRooms(rooms,at,target))return false;
                        host->rebuildPlan();return true;
                    }
                    rooms=prior;
                }
                return false;
            }
            if(op=="link") {
                if(target==at || next["parent"]!=-1 || !between(a["side"],0,3))return false;
                // Keep the chosen threshold. On the far wall, prefer its centre
                // and leave all existing doors and wall decorations in place.
                const int side=(a["side"].toInt()+2)%4;
                const int span=next[side%2?"h":"w"].toInt();
                QSet<int> taken;
                for(int i=0;i<rooms.size();++i) {
                    const auto exit=passage(rooms,target,i);
                    if(exit && exit->side==side)taken.insert(side%2?exit->start.y():exit->start.x());
                }
                if(side==0)for(const auto v:next["items"].toArray())
                    if(v.toArray().at(5)==1)taken.insert(v.toArray()[0].toInt());
                int best=-1;
                for(int x=1;x<span-1;++x) {
                    const auto point=doorway(next,side,x);
                    if(!taken.contains(x) && position(next,point.x(),point.y()) &&
                       std::abs(x-span/2)<std::abs(best-span/2))best=x;
                }
                if(best<0)return false;
                if(best!=span/2)next.insert("back",best);
                next.insert("parent",at);next.insert("side",a["side"]);next.insert("door",a["door"]);
                applyEntry(next);
            } else {
                const int child=room["parent"]==target || target==at?at:target;
                auto link=rooms[child].toObject();
                if(link["parent"].toInt(-1)<0 || (child==at?link["parent"]!=target:link["parent"]!=at) ||
                   (!selected.isEmpty() && selected!=treeDoor(link)))return false;
                link.insert("parent",-1);link.insert("door",-1);link.remove("side");link.remove("back");
                rooms[child]=link;
                if(!validRooms(rooms) || !storeRooms(rooms,child))return false;
                host->rebuildPlan();return true;
            }
            rooms[target]=next;
            if(!validRooms(rooms) || !storeRooms(rooms,target))return false;
            host->rebuildPlan();
            return true;
        }
        // Resolve shared addresses only on the owning host, from its saved, verified room.
        const auto sharedRoute=[&](const QString& id) -> QJsonArray {
            if(!managesRooms(p.id) || !session_.supporterEnabled() || !validId(id))return {};
            if(id==channelId() || ownChannel(id))return {};
            const auto saved=host->savedChannels_.value(id).toObject();
            const auto device=saved["deviceId"].toString(id);
            const auto address=canonicalEndpointHost(saved["address"].toString());
            const int port=saved["port"].toInt();
            const auto name=saved["name"].toString();
            if(a["shareAddress"]!=true || a["address"].toString()!=portalAddress(address,port) ||
               saved.isEmpty() || !saved["protocol"].toString().isEmpty() || !validId(device) ||
               !validEndpointHost(address) || !QHostAddress(address).scopeId().isEmpty() ||
               port<1 || port>65535 || name.isEmpty() || name.size()>96)return {};
            return {id,device,address,port,name};
        };
        const auto mayPlace=[&](const QJsonArray& item) {
            if(item.at(2)!=106 || item.size()!=8)return true;
            return item[7].isString() && managesRooms(p.id) && roomIndex(item[7].toString())>=0;
        };
        if(op=="group") {
            for(const auto item:a["items"].toArray())if(!mayPlace(item.toArray()))return false;
            if(!addGroup(rooms,at,a["items"].toArray(),limit) || !validRooms(rooms) ||
               !storeRooms(rooms,at)) return false;
            publishOffice({{"index",at},{"group",a["items"]}});
            if(history_ && !hasBoard(room["items"].toArray()) && hasBoard(rooms.at(at).toObject()["items"].toArray()))
                refreshBoard();
            host->refreshPets(hostTime(),at);
            return true;
        }
        if(op=="portal") {
            if(!managesRooms(p.id) || !validId(a["to"].toString()) || !session_.supporterEnabled() ||
               !between(a["side"],0,3) || !between(a["x"],1,room[a["side"].toInt()%2?"h":"w"].toInt()-2))return false;
            const auto id=a["to"].toString();
            const auto route=sharedRoute(id);
            if(route.isEmpty())return false;
            const int slot=selected.isEmpty()?-1:doorIndex(room,selected);
            if(!selected.isEmpty()) {
                const auto old=slot<0?QJsonArray{}:room["doors"].toArray()[slot].toArray();
                if(old.size()!=8 || old[1]!=id)return false;
            }
            const auto key=selected.isEmpty()?QUuid::createUuid().toString(QUuid::Id128):selected;
            updateDoor(at,slot,QJsonArray{key,id,a["side"],a["x"],route[1],route[2],route[3],route[4]});
            if(!validRooms(rooms) || !storeRooms(rooms,at))return false;
            host->rebuildPlan();return true;
        } else if(op=="tile") {
            const auto tile=a["tile"].toArray();
            if (a.contains("expect")) {
                const int w=room["w"].toInt();
                if (tile.size()!=3 || !between(tile[0],0,w-1) || !between(tile[1],0,room["h"].toInt()-1))return false;
                const auto cells=room["tiles"].toString();
                const int index=tile[1].toInt()*w+tile[0].toInt();
                const int prior=cells.isEmpty() ? (position(room,tile[0],tile[1]) ? 7 : -1) : cells.at(index).digitValue();
                if (a["expect"]!=prior)return false;
            }
            if (!changeTile(rooms,at,tile) || !validRooms(rooms)) return false;
            for (const auto& other:std::as_const(peers_))
                if (other.office["room"]==at && !position(rooms.at(at).toObject(),other.office["x"],other.office["y"])) return false;
            if (!storeRooms(rooms,at)) return false;
            publishOffice({{"index",at},{"tile",tile}});
            host->refreshPets(hostTime(),at);
            return true;
        } else if(op=="wall") {
            const auto wall=a["wall"].toArray();
            const bool canEditFrame=managesRooms(p.id) && p.capabilities.contains("office-doorframes");
            if(!knownStyle(room,p.officeLimits) || !changeWall(rooms,at,wall,a.value("expect"),
                    std::min(lastWall,p.officeLimits.at(2).toInt(-1)),canEditFrame) || !validRooms(rooms))return false;
            if(!storeRooms(rooms,at))return false;
            if(a["wall"].toArray().size()==5)host->refreshPets(hostTime(),at);
            // Only the occupants and neighboring cutaways display this edge.
            for(int i=0;i<rooms.size();++i)if(i==at || passage(rooms,i,at)) {
                auto* viewer=host->ownChannel(rooms[i].toObject()["id"].toString());
                if(viewer)for(auto* socket:viewer->peers_.keys())viewer->sendPlan(socket,{});
            }
            return true;
        } else if(op=="room" || op=="resize") {
            const auto name=a["name"].toString().simplified();
            if(op=="room") {
                if(!managesRooms(p.id) || rooms.size()>=host->ownedChannelLimit())return false;
                QJsonObject created{{"parent",at},{"door",a["door"]},{"w",a["w"]},{"h",a["h"]},
                    {"theme",a["theme"]},{"name",name},{"items",QJsonArray{}}};
                if(a.contains("side")) created.insert("side",a["side"]);
                if(a.contains("style")) created.insert("style",a["style"]);
                if(!knownStyle(created,p.officeLimits)) return false;
                if(a["singleTile"]==true) {
                    if(!between(a["w"],8,36) || !between(a["h"],6,28) || !between(a["side"],0,3)) return false;
                    const auto entry=doorway(created,(a["side"].toInt()+2)%4);
                    const int w=a["w"].toInt();
                    QString cells(w*a["h"].toInt(),'.');
                    cells[entry.y()*w+entry.x()]='7';
                    created.insert("tiles",cells);
                } else if(a["furnish"]==true) {
                    if(!between(a["theme"],0,lastTheme) || !between(a["w"],8,36) || !between(a["h"],6,28)) return false;
                    created.insert("items",furnish(created));
                }
                // Validate both ends before creating a channel or changing its directory.
                created.insert("id",QString(64,'0'));
                rooms.append(created);
                if(!validRooms(rooms))return false;
                return !host->createOwnedChannel(name,layoutFor(created,rooms)).isEmpty();
            } else {
                if(!knownStyle(room,p.officeLimits) || (!managesRooms(p.id) && name!=channelName()))return false;
                room.insert("name",name);
                if(a.contains("style")) room.insert("style",a["style"]);
                if (room.contains("tiles") && (a["w"]!=room["w"] || a["h"]!=room["h"])) {
                    if (!between(a["w"],8,36) || !between(a["h"],6,28)) return false;
                    const int w=a["w"].toInt(),h=a["h"].toInt(),old=room["w"].toInt();
                    const auto cells=room.value("tiles").toString();
                    // A smaller room must not silently discard painted tiles.
                    for (int n=0;n<cells.size();++n)
                        if ((n%old>=w || n/old>=h) && cells[n]!='.' && cells[n]!='7') return false;
                    // Paint changes the finish, not the shape. Extend a complete
                    // floor right up to a relocated door. Cutouts stay explicit.
                    QString resized(w*h,cells.contains('.') ? QChar('.') : QChar('7'));
                    for (int n=0;n<cells.size();++n) if (n%old<w && n/old<h) resized[(n/old)*w+n%old]=cells[n];
                    room.insert("tiles",resized);
                }
                for(const auto* key:{"w","h","theme"}) room.insert(key,a[key]);
                if(!knownStyle(room,p.officeLimits)) return false;
                for(const auto& other:std::as_const(peers_))
                    if(other.office["room"]==at && !position(room,other.office["x"],other.office["y"])) return false;
                rooms[at]=room;
            }
        } else {
            auto delta=op=="erase" ? QJsonArray{a["x"],a["y"],a.value("layer").isUndefined()?QJsonValue(0):a["layer"]}
                                         : a["item"].toArray();
            // An undo must not overwrite a later edit by a second builder.
            if(a.contains("expect")) {
                if(delta.size()<3 || !a["expect"].isArray())return false;
                const int layer=op=="erase" ? delta.at(2).toInt() : delta.at(5).toInt();
                QJsonArray prior;
                for(const auto value:room["items"].toArray()) {
                    const auto item=value.toArray();
                    if(item.at(0)!=delta.at(0) || item.at(1)!=delta.at(1))continue;
                    if(layer==0 && item.at(5)==2)return false;
                    if(item.at(5).toInt()==layer)prior=item;
                }
                if(prior!=a["expect"].toArray())return false;
            }
            if(op=="place" && !mayPlace(delta)) {
                if(!delta.at(7).isString())return false;
                const auto route=sharedRoute(delta[7].toString());
                if(route.isEmpty())return false;
                delta[7]=route;
            }
            if(!managesRooms(p.id) && (op=="erase"?delta.at(2):delta.at(5)).toInt()==0)
                for(const auto value:room["items"].toArray()) {
                    const auto old=value.toArray();
                    if(old[2]==106 && old.size()==8 && old[0]==delta.at(0) && old[1]==delta.at(1))return false;
                }
            if((op!="erase" && (op!="place" || delta.size()==3)) || !changeItem(rooms,at,delta,limit) || !validRooms(rooms)) return false;
            for(const auto& other:std::as_const(peers_))
                if(other.office["room"]==at && other.office["sit"]==true &&
                   !seatKind(rooms.at(at).toObject(),other.office["x"].toInt(),other.office["y"].toInt())) return false;
            if(!storeRooms(rooms,at)) return false;
            publishOffice({{"index",at},{"delta",delta}});
            if(history_ && !hasBoard(room["items"].toArray()) && hasBoard(rooms.at(at).toObject()["items"].toArray()))
                refreshBoard();
            host->refreshPets(hostTime(),at);
            return true;
        }
        if(!validRooms(rooms))return false;
        const bool rename=room["name"]!=channelName();
        if(rename) {
            try { (void)VoiceSession::validatedName(room["name"].toString()); }
            catch(const std::invalid_argument&) {return false;}
        }
        const auto prior=officePlan();
        if(!storeRooms(rooms,at))return false;
        if(rename && !setChannelName(room["name"].toString())) {
            storeRooms(prior,at);
            return false;
        }
        if(snapshotTimer_.isActive()) {
            // Validate the new boundaries against the current positions even
            // when the guest is slow. Coordinates are relative to this layout.
            sendOfficePositions();
            for(auto* s:peers_.keys())
                if(peers_.contains(s) && std::exchange(peers_[s].pendingPositions,false))
                    sendOfficePositions(s);
        }
        if(!rename)host->rebuildPlan();
        host->refreshPets(hostTime(),at);
        return true;
    }
    const auto current=peers_.constFind(socket);
    if(current==peers_.cend())return false;
    if(current->observer) return writeMessage(socket,{{"type","office"},{"id",current->id},{"person",current->office}});
    publishOffice({{"id",current->id},{"person",current->office}});
    return true;
}

bool LocalChannel::receiveOffice(Client& c,const QJsonObject& data) {
    if(data["denied"]==true) { if(c.id==chatHostId_) emit officeRejected(); return true; }
    if(data.contains("extended") && !data.contains("rooms")) {
        if(c.officeRooms.isEmpty() || data.size()!=2 || !data["extended"].isBool())return false;
        c.extendedOffice=data["extended"].toBool();
        if(c.id==chatHostId_)emit officeChanged();
        emit hostsChanged();
        return true;
    }
    const auto validTrips=[](const QJsonArray& pets,const QJsonArray& rooms) {
        return pets.size()==petCount && std::all_of(pets.cbegin(),pets.cend(),[&](auto trip){return validTrip(trip,rooms);});
    };
    if(data.contains("preview")) {
        const int handle=data["preview"].toInt();
        const int offset=data["offset"].toInt(-1);
        const auto points=data["points"].toArray();
        if(!between(data["preview"],1,65535) || !c.officeHandles.contains(handle) ||
           !data["points"].isArray() || !ChatHistory::validBoardChunk(points,offset)) return false;
        if(&c==officeClient()) emit officeInkPreview(c.id,handle,offset,points.toVariantList());
        return true;
    }
    if(data.contains("pets") && !data.contains("rooms")) {
        const auto pets=data["pets"].toArray();
        if(data.size()!=2 || c.officeRooms.isEmpty() || !c.capabilities.contains("office-pets") ||
           !validTrips(pets,c.officeRooms))return false;
        c.officePets=pets;
        if(c.id==chatHostId_)emit officeChanged();
        return true;
    }
    if(data.contains("pet") || data.contains("touch")) {
        if(c.officeRooms.isEmpty() || !c.capabilities.contains("office-pets") || data.size()!=2)return false;
        if(data.contains("touch")) {
            const auto touch=data["touch"].toArray();
            const auto actor=touch.at(1).toString();
            if(touch.size()!=3 || !between(touch[0],0,petCount-1) || !validId(actor)
               || !between(touch[2],0,c.officeRooms.size()-1))return false;
            if(c.id==chatHostId_ && c.officePeople[ownId()].toObject()["room"]==touch[2] &&
               c.officePeople[actor].toObject()["room"]==touch[2])
                emit officePetTouched(c.id,touch[0].toInt(),actor);
            return true;
        }
        const auto update=data["pet"].toArray();
        if(update.size()!=2 || !between(update[0],0,petCount-1) || !validTrip(update[1],c.officeRooms)
           || c.officePets.size()!=petCount)return false;
        c.officePets[update[0].toInt()]=update[1];
        if(c.id==chatHostId_)emit officeChanged();
        return true;
    }
    if(data.contains("sky")) {
        const auto sky=data["sky"].toArray();
        if(!data["sky"].isArray() || (!sky.isEmpty() && !validSky(sky))) return false;
        c.sky=sky;
        if(!data.contains("rooms")) {
            if(c.officeRooms.isEmpty()) return false;
            if(c.id==chatHostId_) emit officeChanged();
            return true;
        }
    }
    if(data.contains("moves")) {
        const auto moves=data["moves"].toArray();
        if(data.size()!=2 || moves.isEmpty() || moves.size()>ChannelWire::maxMoves)return false;
        for(const auto move:moves) {
            const auto v=move.toArray();
            if(v.size()!=4 || !between(v[3],0,1))return false;
            const auto id=c.officeHandles.value(v[0].toInt());
            auto p=c.officePeople.value(id).toObject();
            if(p.isEmpty())return false;
            const auto room=c.officeRooms.at(p["room"].toInt(-1)).toObject();
            if(!position(room,v[1],v[2]))return false;
            if(v[3]==1) {
                if(!seatKind(room,v[1].toInt(),v[2].toInt()))return false;
                p.insert("sit",true);
            } else p.remove("sit");
            p.insert("x",v[1]); p.insert("y",v[2]);
            c.officePeople.insert(id,p);
        }
        // Keep every accepted position, publish one snapshot per event-loop turn.
        // Chat, room changes and pet actions still notify immediately.
        if(!officeMovementPending_ && (c.id==chatHostId_ || c.id==joinedHostId_)) {
            officeMovementPending_=true;
            QTimer::singleShot(0,this,[this] {
                officeMovementPending_=false;
                emit officeChanged();
            });
        }
        return true;
    } else if(data.contains("ink")) {
        const int at=data["index"].toInt(-1);
        if(at<0 || at>=c.officeRooms.size() || !data["ink"].isArray()) return false;
        auto room=c.officeRooms.at(at).toObject();
        if(room["id"]!=c.id || !hasBoard(room["items"].toArray())) return false;
        auto points=data["replace"]==true ? QJsonArray{} : room["ink"].toArray();
        const auto added=data["ink"].toArray();
        if(data["replace"]!=true && !ChatHistory::validBoard(added,true))return false;
        if(points.isEmpty())points=added;
        else for(const auto v:added)points.append(v);
        // Labels occupy one unit per character, even across consecutive updates.
        if(!ChatHistory::validBoard(points))return false;
        if(points.isEmpty()) room.remove("ink");
        else room.insert("ink",points);
        const bool mayUndo=!points.isEmpty() && data["mayUndo"]==true;
        if(mayUndo) room.insert("mayUndo",true);
        else room.remove("mayUndo");
        c.officeRooms[at]=room;
        auto view=c.roomView.at(at).toMap();
        view.insert("mayUndo",mayUndo);
        view.insert("ink",points.toVariantList());
        c.roomView[at]=view;
        if(data.contains("writer")) emit officeInkPreview(c.id,data["writer"].toInt(),0,{});
    } else if(data.contains("delta") || data.contains("group") || data.contains("tile")) {
        auto rooms=c.officeRooms;
        if(!between(data["index"],0,int(rooms.size())-1)) return false;
        const int at=data["index"].toInt();
        const bool changed=data.contains("tile") ? changeTile(rooms,at,data["tile"].toArray()) :
                           data.contains("group") ? addGroup(rooms,at,data["group"].toArray()) :
                                                 changeItem(rooms,at,data["delta"].toArray());
        if(!changed || !validRooms(rooms,at)) return false;
        c.officeRooms=rooms;
        c.roomView[at]=rooms.at(at).toVariant();
        ++officeLayoutRevision_;
    } else if(data.contains("time") || data.contains("rooms")) {
        const bool initial=c.officeRooms.isEmpty();
        if(data.contains("time")) {
            const auto time=data["time"].toInteger(-1);
            if(time<0 || time>253402300799999LL) return false;
            c.officeEpoch=time-controlClock_.elapsed();
            c.measureOfficeDelay=true;
            if(!data.contains("rooms")) {
                if(c.id==chatHostId_) emit officeClockChanged();
                return !initial;
            }
        } else if(initial)return false;
        auto rooms=data["rooms"].toArray();
        if(!data["extended"].isBool() || rooms.size()>maxRooms)return false;
        int at=-1;
        for(int i=0;i<rooms.size();++i) {
            const auto raw=rooms.at(i).toObject();
            if(raw["id"]==c.id)at=i;
            if(!raw.contains("w") || raw.contains("gate"))continue;
            auto room=layoutFields(raw);
            for(const auto key:{"id","name","ink","mayUndo"})room.insert(key,raw.value(key));
            if(room.size()!=raw.size())rooms[i]=room;
        }
        if(at<0 || !validRooms(rooms,at))return false;
        // Portal endpoints are untrusted host data. Validate before exposing
        // them to the UI or allowing a connection attempt.
        for(const auto value:rooms)for(const auto entry:value.toObject()["doors"].toArray()) {
            const auto door=entry.toArray();
            if(!validId(door[1].toString()))return false;
            if(door.size()==8 && (!validId(door[4].toString()) ||
               !validEndpointHost(door[5].toString()) || !QHostAddress(door[5].toString()).scopeId().isEmpty()))
                return false;
        }
        for(auto it=c.officePeople.begin();it!=c.officePeople.end();++it) {
            auto person=it.value().toObject();
            person.insert("room",at);
            it.value()=person;
        }
        c.extendedOffice=data["extended"].toBool();
        auto pets=emptyTrips(petCount);
        if(data.contains("pets")) {
            pets=data["pets"].toArray();
            if(!c.capabilities.contains("office-pets") || !validTrips(pets,rooms))return false;
        }
        c.officeRooms=rooms;
        c.roomView=rooms.toVariantList();
        ++officeLayoutRevision_;
        c.officePets=pets;
        if(initial)c.south=data["south"].toBool();
        auto look=extensions_["officeLook"].toArray();
        if(initial && validLook(look)) {
            writeMessage(c.socket,{{"type","office"},{"action",QJsonObject{{"op","look"},{"look",look}}}});
        }
    } else {
        const auto id=data["id"].toString();
        if(!validId(id)) return false;
        // The host sends existing occupants before our own initial appearance.
        // Subsequent additions/removals already carry all we need for a local effect.
        const bool present=c.officePeople.contains(id);
        const bool watching=c.id==chatHostId_ && c.id==joinedHostId_ && id!=ownId() && c.officePeople.contains(ownId());
        if(!data.contains("person")) {
            const auto prior=c.officePeople.value(id).toObject();
            if(watching && present)emit officeTransit(c.id,prior["x"].toInt(),prior["y"].toInt(),false,id);
            c.officePeople.remove(id);
            const auto handle=c.officeHandles.key(id);
            if(handle) emit officeInkPreview(c.id,handle,0,{});
            c.officeHandles.remove(handle);
        } else {
            const auto p=data["person"].toObject();
            const int at=p["room"].toInt(-1);
            if(at<0 || at>=c.officeRooms.size() || c.officeRooms.at(at).toObject()["id"]!=c.id || !position(c.officeRooms[at].toObject(),p["x"],p["y"]) ||
               !p["edit"].isBool() || (p.contains("look") && !validLook(p["look"].toArray())) ||
               (p.contains("mood") && !between(p["mood"],0,31)) || p.size()>7 ||
               (p.contains("sit") && (p["sit"]!=true || !seatKind(c.officeRooms[at].toObject(),p["x"].toInt(),p["y"].toInt()))) ||
               (!c.officePeople.contains(id) && c.officePeople.size()>=maximumRosterPeers)) return false;
            if(data.contains("handle")) {
                if(!between(data["handle"],1,65535)) return false;
                const auto handle=quint16(data["handle"].toInt());
                if(c.officeHandles.contains(handle) && c.officeHandles.value(handle)!=id) return false;
                if(c.officePeople.contains(id)) c.officeHandles.remove(c.officeHandles.key(id));
                c.officeHandles.insert(handle,id);
            } else if(!c.officePeople.contains(id)) return false;
            if (data.contains("reaction") && present && between(data["reaction"],1,31)) {
                emit officeReaction(c.id,id,data["reaction"].toInt());
                if (c.officePeople.value(id)==p) return true;
            }
            c.officePeople.insert(id,p);
            if(watching && !present)emit officeTransit(c.id,p["x"].toInt(),p["y"].toInt(),true,id);
        }
    }
    if(c.id==chatHostId_ || c.id==joinedHostId_) emit officeChanged();
    return true;
}
