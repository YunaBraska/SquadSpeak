#pragma once

#include "tls_identity.hpp"
#include "voice_session.hpp"
#include "chat_history.hpp"
#include "media_transport.hpp"
#include <QDateTime>
#include <QDirListing>
#include <QElapsedTimer>
#include <QCache>
#include <QBitArray>
#include <QHash>
#include <QMap>
#include <QJsonObject>
#include <QJsonArray>
#include <QPointer>
#include <QSet>
#include "room_socket.hpp"
#include <QTimer>
#include "channel_game.hpp"
#include <QThreadPool>
#include <QUdpSocket>
#include <QNetworkInterface>
#include <QVariantList>
#include <functional>
#include <memory>

// Hosts channels on one device endpoint, opens text sessions and joins one voice channel. All membership and
// presence messages use mutual TLS; names never authorize a peer.
class LocalChannel final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool screenSharing READ screenSharing NOTIFY screenChanged)
    Q_PROPERTY(QVariantMap screenView READ screenView NOTIFY screenChanged)
    Q_PROPERTY(bool passwordProtected READ passwordProtected NOTIFY stateChanged)
    Q_PROPERTY(bool passwordBusy READ passwordBusy NOTIFY stateChanged)
    Q_PROPERTY(bool passwordRequired READ passwordRequired NOTIFY stateChanged)
    Q_PROPERTY(bool passwordSaved READ passwordSaved NOTIFY stateChanged)
    Q_PROPERTY(int passwordRetrySeconds READ passwordRetrySeconds NOTIFY stateChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY stateChanged)
    Q_PROPERTY(bool initializing READ initializing NOTIFY stateChanged)
    Q_PROPERTY(bool hosting READ hosting NOTIFY stateChanged)
    Q_PROPERTY(bool joined READ joined NOTIFY stateChanged)
    Q_PROPERTY(int receiveAudioBitrate READ receiveAudioBitrate NOTIFY stateChanged)
    Q_PROPERTY(bool requestsAllowed READ requestsAllowed NOTIFY stateChanged)
    Q_PROPERTY(bool directBusy READ directBusy NOTIFY stateChanged)
    Q_PROPERTY(int servicePort READ port NOTIFY stateChanged)
    Q_PROPERTY(int configuredPort READ configuredPort NOTIFY stateChanged)
    Q_PROPERTY(QString channelName READ channelName NOTIFY stateChanged)
    Q_PROPERTY(QString botName READ botName NOTIFY stateChanged)
    Q_PROPERTY(int messageLifetimeDays READ messageLifetimeDays NOTIFY stateChanged)
    Q_PROPERTY(int chatLifetimeDays READ chatLifetimeDays NOTIFY chatChanged)
    Q_PROPERTY(QVariantList controllers READ controllers NOTIFY controlChanged)
    Q_PROPERTY(QVariantList remoteOffers READ remoteOffers NOTIFY hostsChanged)
    Q_PROPERTY(QVariantList controlRequests READ controlRequests NOTIFY requestsChanged)
    Q_PROPERTY(QString controlTargetName READ controlTargetName NOTIFY controlChanged)
    Q_PROPERTY(QString controlStatus READ controlStatus NOTIFY controlChanged)
    Q_PROPERTY(bool controlConnected READ controlConnected NOTIFY controlChanged)
    Q_PROPERTY(bool remoteMode READ remoteMode NOTIFY remoteChanged)
    Q_PROPERTY(bool remoteAllowed READ remoteAllowed NOTIFY remoteChanged)
    Q_PROPERTY(QVariantMap remoteView READ remoteView NOTIFY remoteChanged)
    Q_PROPERTY(QVariantMap remoteLevels READ remoteLevels NOTIFY remoteLevelsChanged)
    Q_PROPERTY(QString ownId READ ownId NOTIFY stateChanged)
    Q_PROPERTY(QString channelId READ channelId NOTIFY stateChanged)
    Q_PROPERTY(QVariantList ownedChannels READ ownedChannels NOTIFY ownedChannelsChanged)
    Q_PROPERTY(QString chatHostId READ chatHostId NOTIFY chatChanged)
    Q_PROPERTY(QVariantList notices READ notices NOTIFY chatChanged)
    Q_PROPERTY(QVariantMap officePictures READ officePictures NOTIFY officePhotoChanged)
    Q_PROPERTY(QString officePhoto READ officePhoto NOTIFY officePhotoChanged)
    Q_PROPERTY(QVariantMap office READ office NOTIFY officeChanged)
    Q_PROPERTY(QVariantList reactionOrder READ reactionOrder NOTIFY reactionOrderChanged)
    Q_PROPERTY(QVariantList officePortalTargets READ officePortalTargets NOTIFY officeChanged)
    Q_PROPERTY(QVariantMap officeCatalog READ officeCatalog CONSTANT)
    Q_PROPERTY(QVariantList games READ games NOTIFY chatChanged)
    Q_PROPERTY(QVariantList pausedGames READ pausedGames NOTIFY pausedGamesChanged)
    Q_PROPERTY(QString gameId READ gameId NOTIFY chatChanged)
    Q_PROPERTY(QVariantMap currentGame READ currentGame NOTIFY chatChanged)
    Q_PROPERTY(QStringList arcadeGames READ arcadeGames NOTIFY chatChanged)
    Q_PROPERTY(QVariantMap arcadeRules READ arcadeRules CONSTANT)
    Q_PROPERTY(bool canStartArcade READ canStartArcade NOTIFY chatChanged)
    Q_PROPERTY(bool canJoinGame READ canJoinGame NOTIFY chatChanged)
    Q_PROPERTY(bool canStartGame READ canStartGame NOTIFY chatChanged)
    Q_PROPERTY(QVariantList chatMembers READ chatMembers NOTIFY participantsChanged)
    Q_PROPERTY(QStringList chatOnlineIds READ chatOnlineIds NOTIFY participantsChanged)
    Q_PROPERTY(bool chatPresenceKnown READ chatPresenceKnown NOTIFY participantsChanged)
    Q_PROPERTY(QString joinedHostId READ joinedHostId NOTIFY stateChanged)
    Q_PROPERTY(QString status READ status NOTIFY stateChanged)
    Q_PROPERTY(QVariantList hosts READ hosts NOTIFY hostsChanged)
    Q_PROPERTY(QVariantList availableHosts READ availableHosts NOTIFY hostsChanged)
    Q_PROPERTY(QString discoveryError READ discoveryError NOTIFY hostsChanged)
    Q_PROPERTY(bool discoverySearching READ discoverySearching NOTIFY discoverySearchChanged)
    Q_PROPERTY(QVariantList savedChannels READ savedChannels NOTIFY hostsChanged)
    Q_PROPERTY(QVariantList participants READ participants NOTIFY participantsChanged)
    Q_PROPERTY(QVariantList audioSources READ audioSources NOTIFY participantsChanged)
    Q_PROPERTY(QVariantMap chatBot READ chatBot NOTIFY participantsChanged)
    Q_PROPERTY(QVariantList hostParticipants READ hostParticipants NOTIFY hostParticipantsChanged)
    Q_PROPERTY(QVariantList hostClients READ hostClients NOTIFY hostParticipantsChanged)
    Q_PROPERTY(QVariantList privateChats READ privateChats NOTIFY hostsChanged)
    Q_PROPERTY(bool privateBlocked READ privateBlocked NOTIFY chatChanged)
    Q_PROPERTY(bool privateBlockedByMe READ privateBlockedByMe NOTIFY chatChanged)
    Q_PROPERTY(bool privateChat READ privateChat NOTIFY chatChanged)
    Q_PROPERTY(int privateLifetimeDays READ privateLifetimeDays NOTIFY stateChanged)
    Q_PROPERTY(QVariantList roomAccess READ roomAccess NOTIFY roomAccessChanged)
    Q_PROPERTY(QVariantList blockedClients READ blockedClients NOTIFY stateChanged)
    Q_PROPERTY(QVariantList requests READ requests NOTIFY requestsChanged)
    Q_PROPERTY(QVariantList messages READ messages NOTIFY chatChanged)
    Q_PROPERTY(QVariantList scopedMessages READ scopedMessages NOTIFY chatChanged)
    Q_PROPERTY(qint64 firstUnread READ firstUnread NOTIFY chatChanged)
    Q_PROPERTY(bool chatReady READ chatReady NOTIFY chatChanged)
    Q_PROPERTY(bool externalChat READ externalChat NOTIFY chatChanged)
    Q_PROPERTY(QString phoneRoom READ phoneRoom NOTIFY stateChanged)
    Q_PROPERTY(bool chatPending READ chatPending NOTIFY chatChanged)
    Q_PROPERTY(bool historyLoading READ historyLoading NOTIFY chatChanged)
    Q_PROPERTY(bool hasOlderMessages READ hasOlderMessages NOTIFY chatChanged)
    Q_PROPERTY(bool hasNewerMessages READ hasNewerMessages NOTIFY chatChanged)
    Q_PROPERTY(QString chatError READ chatError NOTIFY chatChanged)
    Q_PROPERTY(int imageRevision READ imageRevision NOTIFY imagesChanged)
public:
    explicit LocalChannel(VoiceSession& session, QString storageFile,
                          std::optional<TlsIdentity> identity = std::nullopt,
                          std::function<qint64()> clock = QDateTime::currentMSecsSinceEpoch,
                          QObject* parent = nullptr, bool hostOnly = false);
    ~LocalChannel() override;
    [[nodiscard]] bool passwordProtected() const { return !security_.value("verifier").toString().isEmpty(); }
    [[nodiscard]] bool passwordBusy() const { return passwordBusy_; }
    [[nodiscard]] bool passwordRequired() const;
    [[nodiscard]] bool passwordSaved() const;
    [[nodiscard]] int passwordRetrySeconds() const;
    [[nodiscard]] static bool validHostPassword(const QString& password);
    Q_INVOKABLE bool setHostPassword(const QString& password);
    Q_INVOKABLE bool submitPassword(const QString& password, bool remember);
    Q_INVOKABLE bool forgetPassword();
    [[nodiscard]] bool ready() const { return identity_.has_value(); }
    [[nodiscard]] bool initializing() const { return initializing_; }
    [[nodiscard]] bool hosting() const { return hosting_; }
    [[nodiscard]] bool directBusy() const { return !direct_.isNull(); }
    [[nodiscard]] bool joined() const;
    [[nodiscard]] squad::MicrophoneMode microphoneMode() const;
    [[nodiscard]] int receiveAudioBitrate() const;
    [[nodiscard]] bool requestsAllowed() const { return hostOnly_ || requestsAllowed_; }
    [[nodiscard]] QString ownId() const { return identity_ ? identity_->id() : QString{}; }
    [[nodiscard]] QString channelId() const { return channelId_.isEmpty() ? ownId() : channelId_; }
    [[nodiscard]] QVariantList ownedChannels() const;
    static constexpr int standardOwnedChannelLimit = 3;
    static constexpr int supporterOwnedChannelLimit = 32;
    Q_INVOKABLE int ownedChannelLimit() const;
    [[nodiscard]] QVariantList officePortalTargets() const;
    Q_INVOKABLE LocalChannel* ownChannel(const QString& id) const;
    Q_INVOKABLE QString addOwnedChannel(const QString& name);
    Q_INVOKABLE bool removeOwnedChannel(const QString& id);
    [[nodiscard]] QString radioStorageFile() const { return storageFile_ + ".radio.json"; }
    [[nodiscard]] QString joinedHostId() const { return joinedHostId_; }
    [[nodiscard]] QString status() const;
    [[nodiscard]] quint16 port() const { return service_ ? service_->port() : server_.serverPort(); }
    [[nodiscard]] int configuredPort() const { return service_ ? service_->configuredPort() : configuredPort_; }
    [[nodiscard]] QString channelName() const { return channelName_; }
    [[nodiscard]] QString hostDisplayName() const { return service_ ? service_->hostDisplayName() : hostOnly_ ? hostName_ : session_.userName(); }
    [[nodiscard]] QString botName() const { return botName_; }
    Q_INVOKABLE bool setBotName(const QString& name);
    [[nodiscard]] QVariantList audioSources() const;
    [[nodiscard]] QVariantMap chatBot() const;
    Q_INVOKABLE bool setChannelName(const QString& name);
    // Applies host-only settings atomically. Permission lists add entries;
    // Existing bans survive approvals until removal or contact expiry.
    bool configureHost(const QJsonObject& configuration);
    [[nodiscard]] QJsonObject hostConfiguration() const;
    [[nodiscard]] int messageLifetimeDays() const { return session_.supporterEnabled() ? messageLifetimeDays_ : std::min(messageLifetimeDays_, 30); }
    [[nodiscard]] int chatLifetimeDays() const;
    Q_INVOKABLE bool setConfiguredPort(int port);
    Q_INVOKABLE bool setMessageLifetimeDays(int days);
    [[nodiscard]] QVariantList hosts() const;
    [[nodiscard]] QVariantList availableHosts() const;
    [[nodiscard]] QString discoveryError() const { return discovery_.error; }
    [[nodiscard]] bool discoverySearching() const { return discovery_.searching; }
    [[nodiscard]] QVariantList savedChannels() const;
    [[nodiscard]] QVariantList participants() const;
    [[nodiscard]] QVariantList chatMembers() const;
    [[nodiscard]] QStringList chatOnlineIds() const;
    [[nodiscard]] bool chatPresenceKnown() const;
    [[nodiscard]] QString chatHostId() const { return chatHostId_; }
    [[nodiscard]] QVariantList hostParticipants() const;
    [[nodiscard]] QVariantList hostClients() const;
    [[nodiscard]] QVariantList roomAccess() const;
    [[nodiscard]] QVariantList blockedClients() const;
    [[nodiscard]] QVariantList requests() const;
    [[nodiscard]] QVariantList controllers() const;
    [[nodiscard]] QVariantList remoteOffers() const;
    [[nodiscard]] QVariantList controlRequests() const;
    [[nodiscard]] QVariantList messages() const;
    [[nodiscard]] QVariantList scopedMessages() const;
    Q_PROPERTY(bool nearbyWifi READ nearbyWifi CONSTANT)
    [[nodiscard]] bool nearbyWifi() const;
    Q_INVOKABLE bool openNearbyWifi();
    Q_INVOKABLE bool exportProfile(const QUrl& file) const;
    Q_INVOKABLE bool importProfile(const QUrl& file);
    Q_INVOKABLE bool sendScopedChat(const QString& target, const QString& text);
    [[nodiscard]] QVariantList notices() const;
    [[nodiscard]] bool chatReady() const;
    [[nodiscard]] bool externalChat() const;
    [[nodiscard]] bool joinedExternalVoice() const;
    Q_INVOKABLE bool addMumble(const QString& endpoint, const QString& password = {});
    Q_INVOKABLE bool addTeamSpeak(const QString& endpoint, const QString& password = {});
    Q_INVOKABLE bool confirmExternalJoin(bool confirmed);
    // Inspect an invitation without opening a socket or adding a saved server.
    Q_INVOKABLE static QVariantMap phoneTarget(const QString& input, const QString& provider = {});
    Q_INVOKABLE QString phoneName(const QString& code) const;
    Q_INVOKABLE bool callPhone(const QString& room, const QVariantList& item, const QString& name, const QString& password);
    Q_INVOKABLE bool hangUpPhone();
    [[nodiscard]] QString phoneRoom() const;
    Q_INVOKABLE QString teamSpeakIdentityId() const;
    Q_INVOKABLE QVariantMap prepareTeamSpeakIdentityImport(const QUrl& file);
    Q_INVOKABLE bool confirmTeamSpeakIdentityImport();
    Q_INVOKABLE void cancelTeamSpeakIdentityImport();
    [[nodiscard]] bool chatPending() const;
    [[nodiscard]] bool historyLoading() const;
    [[nodiscard]] bool hasOlderMessages() const;
    [[nodiscard]] bool hasNewerMessages() const;
    [[nodiscard]] qint64 firstUnread() const;
    Q_INVOKABLE bool loadMessage(qint64 sequence);
    Q_INVOKABLE bool loadOlderMessages();
    Q_INVOKABLE bool loadNewerMessages();
    Q_INVOKABLE bool refreshChat();
    [[nodiscard]] QString chatError() const;
    [[nodiscard]] QVariantList privateChats() const;
    [[nodiscard]] bool privateChat() const;
    [[nodiscard]] bool privateBlocked() const;
    [[nodiscard]] bool privateBlockedByMe() const;
    [[nodiscard]] int privateLifetimeDays() const;
    Q_INVOKABLE bool setPrivateLifetimeDays(int days);
    Q_INVOKABLE bool canPrivateChat(const QString& hostId, const QString& peerId) const;
    Q_INVOKABLE bool openPrivateChat(const QString& hostId, const QString& peerId);
    Q_INVOKABLE bool setPrivateBlocked(const QString& conversation, bool blocked);
    [[nodiscard]] QVariantMap office() const;
    [[nodiscard]] QVariantMap officeCatalog() const;
    Q_INVOKABLE qint64 officeNow() const;
    Q_INVOKABLE QVariantMap funkenMap() const;
    Q_INVOKABLE QVariantMap funkenPreview(int x, int y, int kind, int rotation, int guard = -1) const;
    Q_INVOKABLE QVariantMap funkenInspect(int x, int y) const;
    Q_INVOKABLE void officeTelevision(bool visible, const QVariantList& frames = {});
    [[nodiscard]] QVariantMap officePictures() const { return officePictures_; }
    [[nodiscard]] QString officePhoto() const { return officePhoto_; }
    Q_INVOKABLE QList<QPointF> officeRoute(const QJsonObject& floor, const QPointF& from, const QPointF& to) const;
    [[nodiscard]] QVariantList reactionOrder() const;
    Q_INVOKABLE bool reactInOffice(const QString& host, int emoji);
    Q_INVOKABLE bool officeAction(const QString& host, const QVariantMap& action);
    [[nodiscard]] QVariantList games() const;
    [[nodiscard]] QVariantList pausedGames() const;
    Q_INVOKABLE bool stopPausedGame(const QString& id);
    [[nodiscard]] QString gameId() const;
    [[nodiscard]] QStringList arcadeGames() const;
    [[nodiscard]] QVariantMap arcadeRules() const;
    Q_INVOKABLE QString wordGuessKey(const QString& upper) const { return Arcade::Party::wordKey(upper); }
    [[nodiscard]] bool canStartArcade() const;
    [[nodiscard]] bool canJoinGame() const;
    [[nodiscard]] bool canStartGame() const;
    [[nodiscard]] QVariantMap currentGame() const;
    Q_INVOKABLE QVariantMap gameView(const QString& host, const QString& id, const QString& identity = {}) const;
    Q_INVOKABLE bool gameAction(const QString& action, const QVariantMap& selection, const QString& host = {}, const QString& identity = {});
    Q_INVOKABLE bool sendChat(const QString& text, const QByteArray& image = {});
    bool sendSystemMessage(const QString& text);
    // Reads one bounded page from this owned channel, without joining as a user.
    // query accepts cursor and direction (latest/older/newer). Invalid queries
    // throw invalid_argument; unavailable storage and I/O failures throw.
    [[nodiscard]] QJsonObject hostHistory(const QJsonObject& query = {});
    Q_INVOKABLE bool requestImage(const QString& hash);
    Q_INVOKABLE QString imageSource(const QString& hash) const;
    [[nodiscard]] int imageRevision() const { return imageRevision_; }
    [[nodiscard]] QString controlTargetName() const { return control_.value("target").toObject().value("name").toString(); }
    [[nodiscard]] QString controlStatus() const { return controlStatus_; }
    [[nodiscard]] bool controlConnected() const { return controlConnected_; }
    [[nodiscard]] bool remoteMode() const { return !hostOnly_ && control_.value("remoteMode").toBool(); }
    [[nodiscard]] bool remoteAllowed() const { return remoteAllowed_; }
    [[nodiscard]] QVariantMap remoteView() const { return remoteView_; }
    [[nodiscard]] QVariantMap remoteLevels() const { return remoteLevels_; }
    bool publishLevels(const QVariantMap& levels);
    Q_INVOKABLE bool initialize(bool hostOnly = false);
    Q_INVOKABLE bool startDiscovery();
    Q_INVOKABLE bool setDiscoverySearch(bool enabled);
    Q_INVOKABLE bool startHost();
    // The device endpoint also answers identity requests when no channel is open.
    static constexpr quint16 defaultPort = 48763;
    bool startService(const QHostAddress& address = QHostAddress::Any, quint16 port = defaultPort);
    bool listen(const QHostAddress& address, quint16 port = 0);
    Q_INVOKABLE bool stopHost();
    Q_INVOKABLE bool join(const QString& hostId, const QString& address, int port);
    Q_INVOKABLE bool joinAddress(const QString& endpoint);
    Q_INVOKABLE bool openAddress(const QString& endpoint, bool nativeOnly = false);
    Q_INVOKABLE QVariantMap channelInvitation(const QString& hostId, const QString& endpoint) const;
    Q_INVOKABLE QVariantMap roomInvitation(const QString& hostId, const QStringList& endpoints) const;
    Q_INVOKABLE bool lookupPublicAddress(const QString& hostId);
    Q_INVOKABLE QStringList channelAddresses(const QString& hostId) const;
    Q_INVOKABLE bool openChat(const QString& hostId, const QString& address, int port);
    Q_INVOKABLE bool openSavedChat(const QString& hostId);
    Q_INVOKABLE bool closeChat(const QString& hostId);
    Q_INVOKABLE bool joinSaved(const QString& hostId);
    Q_INVOKABLE bool joinHomeGame();
    Q_INVOKABLE bool setAutoJoin(const QString& hostId, bool enabled);
    Q_INVOKABLE bool removeChannel(const QString& hostId);
    Q_INVOKABLE bool approveAddress(const QString& endpoint);
    Q_INVOKABLE bool pairAddress(const QString& endpoint);
    Q_INVOKABLE bool decideControl(const QString& peerId, bool allow);
    Q_INVOKABLE bool setRemotePermission(const QString& peerId, bool allow);
    Q_INVOKABLE bool chooseRemoteOffer(const QString& hostId);
    Q_INVOKABLE bool setRemoteMode(bool enabled);
    Q_INVOKABLE bool remoteAction(const QString& action, const QVariantMap& data = {});
    Q_INVOKABLE bool markChatRead(const QString& hostId, qint64 lastVisibleSequence);
    Q_INVOKABLE bool clearControlTarget();
    Q_INVOKABLE bool leave();
    Q_INVOKABLE bool decide(const QString& peerId, bool allow);
    Q_INVOKABLE QVariantMap roomManagement(const QString& room) const;
    Q_INVOKABLE bool manageRoom(const QString& room, const QString& action, const QString& value = {});
    bool setHeadlessOwner(const QString& id);
    Q_INVOKABLE bool kick(const QString& peerId);
    Q_INVOKABLE bool setBlocked(const QString& peerId, bool blocked);
    Q_INVOKABLE bool setRequestsAllowed(bool allowed);
    // Payload entrypoints remain bounded and permission-checked; the host
    // attaches the authenticated sender rather than accepting a claimed one.
    // An empty packet ends an active TeamSpeak talk burst, including after mute.
    [[nodiscard]] std::shared_ptr<squad::VoicePort> voicePort() const { return voicePort_; }
    bool sendAudio(const QByteArray& packet);
    [[nodiscard]] int audioPacketLimit() const;
    bool setMusicState(const QString& name, const QString& state, bool active);
    bool sendMusic(const QByteArray& packet, bool forwarded = false);
    [[nodiscard]] QString musicId() const;
    [[nodiscard]] bool listeningAtHome() const;
    [[nodiscard]] bool screenSharing() const { return screenSharing_; }
    [[nodiscard]] QVariantMap screenView() const;
    Q_INVOKABLE QVariantMap screenInfo(const QString& hostId) const;
    // Only the owning capture pipeline may publish. Viewing inherits an existing
    // admitted text connection and uses a separate TLS stream on the same port.
    bool setScreenSharing(bool active);
    bool setScreenAudio(bool enabled);
    bool sendScreenAudio(const QByteArray& packet, double level = 1.0);
    [[nodiscard]] QSet<int> screenTiers() const;
    [[nodiscard]] qint64 screenBytesSent() const { return screenBytesSent_; }
    [[nodiscard]] bool screenNeedsKeyFrame(int tier) const;
    bool reportScreenEncodeTime(int milliseconds);
    bool sendScreenFrame(int tier, const QJsonObject& format, const QByteArray& packet, bool keyFrame);
    Q_INVOKABLE bool watchScreen(const QString& hostId, bool enabled, int minimumTier = 0, bool audio = false);
    bool acknowledgeScreen(const QString& hostId, qint64 serial, int decodeMilliseconds);

signals:
    void externalJoinConfirmationRequested();
    void publicAddressFound(const QString& hostId, const QString& endpoint);
    void ownedChannelsChanged();
    void screenChanged();
    void screenFrameReceived(const QString& hostId, qint64 serial, const QJsonObject& format, const QByteArray& packet);
    void hostPasswordSaved(bool success);
    void stateChanged();
    void hostsChanged();
    void discoverySearchChanged();
    void participantsChanged();
    void contactsObserved(const QStringList& ids);
    void roomAccessChanged();
    void hostParticipantsChanged();
    void requestsChanged();
    void controlChanged();
    void remoteChanged();
    void remoteLevelsChanged();
    void remoteChatSent(const QString& text);
    void remoteChatFailed(const QString& error);
    void audioReceived(const QString& peerId, const QByteArray& packet, int missing = 0, int missingFrameSamples = 960, bool last = false);
    void officeChanged();
    void roomRadioRequested(int direction, const QString& station);
    void officeClockChanged();
    void officePhotoChanged();
    void officeRejected();
    void officeInkPreview(const QString& room, int handle, int offset, const QVariantList& points);
    void reactionOrderChanged();
    void officeReaction(const QString& room, const QString& person, int emoji);
    void officeTransit(const QString& room, int x, int y, bool arriving, const QString& person);
    void officePetTouched(const QString& host, int slot, const QString& actor);
    void officeSpeech(const QString& host, const QVariantMap& message);
    void chatChanged();
    void pausedGamesChanged();
    void chatSent(const QString& text, const QString& hostId);
    void chatNotification(const QString& hostId, const QVariantMap& message);
    void gameUpdated();
    void gameInvitation(const QString& hostId, const QVariantMap& game);
    void imagesChanged();
    void channelEvent(const QString& kind, const QString& text = {});
private:
    QJsonObject funkenGame() const;
    static QSet<QString> storedContacts(const QJsonObject& state);
    static QString conversationId(const QString& host, QString a, QString b);
    void maintainContacts(bool observeChange = false);
    LocalChannel(VoiceSession& session, QString storageFile, std::optional<TlsIdentity> identity,
                 std::function<qint64()> clock, QObject* parent, LocalChannel* service, QString channelId, bool hostOnly);
    LocalChannel* service_ = nullptr;
    QString channelId_;
    QStringList ownedIds_;
    QHash<QString, std::shared_ptr<LocalChannel>> owned_;
    bool syncOwnedChannels();
    QJsonArray channelDirectory() const;
    QJsonObject directoryAdvertisement() const;
    static QJsonArray readChannelDirectory(const QJsonObject& message);
    bool receiveDirectory(const QString& device, const QJsonObject& message, const QString& address,
                          quint16 port, bool direct, bool scanned);
    void acceptSocket(RoomSocket* socket);
    void dispatchMessage(RoomSocket* socket, const QJsonObject& message);
    struct Client;
    struct ExternalVoice final {
        void* handle = nullptr;
        QString id, address, name, active, requested, provider, phoneRoom, nickname;
        quint16 port = 9987;
        QJsonObject state, lastPresence;
        struct Audio final {
            QString peer;
            qint64 highest = -1, delivered = -1, received = -1;
            struct Packet final { QByteArray payload; qint64 received; int ticks; bool last; };
            QMap<qint64, Packet> pending;
            int lastTicks = 1;
            bool ended = false;
        };
        // Provider packets are drained on the room media thread. Control
        // changes publish just the active, audible provider IDs.
        std::mutex mediaLock;
        QHash<QString,QString> audible;
        QHash<QString, Audio> audioSequences;
        bool waitingForRoster = false;
        QByteArray buffer = QByteArray(512 * 1024, Qt::Uninitialized);
        bool connected = false;
        bool movePending = false;
        std::atomic_bool sendingAudio{false};
        qint64 sequence = 0;
        ~ExternalVoice();
    };
    std::shared_ptr<ExternalVoice> external_;
    QString pendingExternalJoin_;
    QTimer* externalTimer_ = nullptr;
    bool addExternal(const QString& provider, const QString& endpoint, const QString& password,
                     const QString& room = {}, const QString& nickname = {});
    void probeExternal(const QString& address, quint16 mumblePort, quint16 teamSpeakPort);
    bool joinExternal(const QString& id, const QString& password = {}, bool remember = false, bool departureConfirmed = false,
                      const QString& room = {}, const QString& nickname = {});
    void startExternalAudio();
    void refreshExternalAudio();
    void pollExternal(const std::shared_ptr<ExternalVoice>& connection);
    void externalEvent(const QJsonObject& event);
    bool externalCommand(const QJsonObject& command);
    void disconnectExternal();
    [[nodiscard]] QString externalUserName() const;
    void externalState(const QJsonObject& state);
    bool sendExternalChat(Client& client, const QString& text);
    bool openExternalPrivate(const QString& host, const QString& peer);
    bool saveTeamSpeakIdentity(const QJsonObject& identity);
    QJsonObject pendingTeamSpeakIdentity_;
    struct Client final {
        QJsonArray officeRooms, officePets;
        QVariantList roomView;
        bool extendedOffice = false;
        bool openedByDoor = false;
        QJsonObject officePeople;
        QHash<quint16,QString> officeHandles;
        QJsonArray sky;
        qint64 officeEpoch = 0;
        bool measureOfficeDelay = false;
        bool south = false;
        void clearOffice() {
            officePeople={}; officeHandles.clear(); officeRooms={}; roomView={};
            officePets={}; sky={};
            officeEpoch=0; measureOfficeDelay=false; south=false; extendedOffice=false;
        }
        QString id;
        QString deviceId;
        QString meeting;
        QVariantMap management;
        QString providerChannel;
        QString providerPeer;
        QString provider;
        bool external() const { return !provider.isEmpty(); }
        bool externalCanSend = false;
        QString privatePeer;
        QSslCertificate privateCertificate;
        bool blockedByMe = false, blockedByPeer = false, privatePeerOnline = false;
        qint64 privateExpires = 0;
        QHash<QString, QJsonObject> privateImages;
        QString pendingText;
        QString name;
        QString address;
        quint16 port = 0;
        QPointer<RoomSocket> socket;
        QJsonObject lastPresence;
        qint64 orderedAudioUntil = 0;
        struct EarlyAudio { QString source; QByteArray packet; qint64 expires; int missing; };
        QList<EarlyAudio> earlyAudio;
        QByteArray buffer, rosterBuffer, planBuffer;
        QString rosterId;
        qint64 rosterExpected = 0;
        QPointer<RoomSocket> screenSocket;
        QByteArray screenBuffer, screenPacket;
        QJsonObject screenFormat;
        qint64 screenSerial = 0, screenLastSerial = 0;
        QBitArray screenChunks;
        bool screenDatagram = false;
        std::shared_ptr<squad::MediaTransport> screenMedia;
        qsizetype screenSize = 0;
        bool screenAvailable = false, screenWanted = false;
        bool screenAudioAvailable = false, screenAudioWanted = false;
        int screenTier = -1, screenMinimumTier = 0;
        QString screenStatus;
        bool accepted = false;
        bool voice = false;
        bool adaptiveAudio = false;
        std::shared_ptr<squad::MediaTransport> media;
        int audioBitrate = 32;
        int messageLifetimeDays = 1;
        bool reconnectWanted = true;
        bool rosterSeen = false;
        QString access = QStringLiteral("connecting");
        QString status;
        QVariantList members;
        QStringList onlineIds;
        bool presenceKnown = false;
        qint64 reply = 0;
        qint64 probe = 0;
        qint64 reconnectAt = 0;
        int reconnectFailures = 0;
        QString password;
        qint64 passwordRetryAt = 0;
        bool passwordRequired = false;
        bool rememberPassword = false;
        bool passwordSent = false;
        bool passwordAutoRetry = false;
        QByteArray chatKey;
        QString chatEpoch;
        QJsonArray messages;
        QVariantList scopedMessages;
        QVariantList notices;
        QJsonArray games;
        QString gameId;
        // Only discrete inputs wait for acknowledgement. Continuous controls use the latest sample.
        QList<QJsonObject> plays;
        QJsonObject pendingMotion;
        qint64 lastChatSequence = 0;
        qint64 unreadExpires = 0;
        qint64 firstUnread = 0;
        QJsonObject pending;
        QByteArray pendingImage;
        QString chatError;
        qint64 serverTime = 0;
        qint64 pendingUntil = 0;
        QElapsedTimer chatClock;
        QString historyRequest;
        QString historyDirection;
        qint64 historyCursor = 0;
        bool hasOlder = false;
        bool hasNewer = false;
        QSet<QString> capabilities;
        bool capabilitiesAdvertised = false;
    };
    bool screenBusy(const Client* receiver, const LocalChannel* sender) const;
    bool receivesScreenAudio(const Client& client) const;
    Client* chatClient() const;
    Client* officeClient() const;
    Client* passwordClient() const;
    void addNotice(Client& client, const QString& kind, const QString& member, const QString& name);
    void observeMembers(Client& client, const QVariantList& members, bool announce, const QJsonObject& departures = {});
    bool openConnection(const QString& id, const QString& address, int port, bool voice, bool automatic,
                        const QString& doorOwner = {}, const QString& meeting = {});
    void cancelDoor();
    QPair<QString, int> channelEndpoint(const QString& id) const;
    void selectChat(const QString& id);
    bool setClientStatus(Client& client, QString text, bool result = true);
    void closeClients();
    Client* privateTransport(const QString& device) const;
    void rememberPrivatePeer(RoomSocket* socket, bool joining = false);
    void maintainPrivate();
    static bool validPrivateState(const QJsonObject& security);
    void hostPrivate(RoomSocket* socket, const QJsonObject& payload);
    bool clientPrivate(Client& transport, const QJsonObject& message);
    QJsonObject privateContact(const QString& viewer, const QString& other);
    void publishPrivate(const QString& conversation, const QJsonObject& payload = {});
    void publishPrivateContacts(const QString& peer = {});
    void publishPrivateReceipt(const QString& conversation, const QJsonObject& record, qint64 now);
    ChatHistory* privateHistory(const QString& conversation);
    bool sendPrivate(Client& client, const QString& text, const QByteArray& image);
    QJsonObject openPrivateRecord(Client& client, QJsonObject record);
    bool applyChat(Client& client, QJsonObject payload, bool keyMessage = false);
    QCache<QString, ChatHistory> privateHistories_{8};
    std::optional<QDirListing> privateCleanup_;
    QDirListing::const_iterator privateCleanupEntry_;
    bool sendChatCommand(Client& client, const QJsonObject& payload);
    bool sendChatCommand(const QJsonObject& payload);
    bool submitPassword(Client& client, const QString& password, bool remember);
    struct Relay;
    struct VoiceNetwork;
    std::unique_ptr<VoiceNetwork> voiceNetwork_;
    std::shared_ptr<squad::VoicePort> voicePort_=std::make_shared<squad::VoicePort>();
    VoiceNetwork& voiceNetwork();
    QThread& networkThread();
    void refreshMicrophone();
    void refreshListeners();
    void refreshRelay();
    QString voiceGroup(const QString& id) const;
    struct Peer final {
        QJsonObject office;
        QJsonArray officeLimits;
        quint16 officeHandle = 0;
        quint32 officeAccess = 0;
        bool officeMoved = false;
        qint64 officeWindow = 0;
        int officeRequests = 0, officeEdits = 0;
        qint64 nextStroke = 0, nextLure = 0;
        QString language;
        QString id;
        QString name;
        QString address;
        QString channel;
        quint16 servicePort = 0;
        QByteArray buffer;
        bool joined = false;
        bool closing = false;
        bool observer = false;
        bool adaptiveAudio = false;
        std::shared_ptr<squad::MediaTransport> media;
        bool remoteOffers = false;
        QSet<QString> capabilities;
        bool capabilitiesAdvertised = false;
        int bestAudioTier() const { return capabilities.contains(QStringLiteral("audio-stereo")) ? 0
            : capabilities.contains(QStringLiteral("audio-64")) ? 1 : 2; }
        int audioTier = 2;
        int badAudioSamples = 0;
        int goodAudioSamples = 0;
        qint64 audioProbe = 0;
        qint64 audioProbeSent = -1;
        qint64 audioSampled = -1000;
        std::shared_ptr<Relay> relay;
        bool available = true;
        bool muted = true;
        bool deafened = false;
        bool sleeping = false;
        QString avatar = QStringLiteral("mossling");
        qint64 lastActive = 0;
        qint64 gameWindow = 0;
        int gameRequests = 0, arcadeInputs = 0;
        QSet<QString> gameInvitations;
        QJsonObject lastGameView;
        QJsonObject lastOffice;
        QByteArray remoteMetadataDigest;
        bool officeDirty = false;
        QString pendingGame;
        bool pendingPositions = false;
        bool pending = false;
        bool controller = false;
        bool held = false;
        bool passwordChecking = false;
        QByteArray passwordVerified;
        QString meeting;
        qint64 revision = 0;
        qint64 lastActivity = 0;
        QJsonObject imageRequest;
        QJsonObject lastRoster, pendingRoster, snapshotRoster;
        QByteArray imageUpload;
        bool imageProcessing = false;
        QByteArray snapshot;
        QString snapshotId;
        qint64 snapshotOffset = 0;
        bool snapshotWaiting = false;
        bool snapshotDirty = false;
        QJsonObject remoteImageRequest;
    };
    struct Viewer final {
        QString id;
        QByteArray buffer, packet;
        QJsonObject format;
        qsizetype offset = 0;
        qint64 serial = 0, sent = 0, goodSince = -1, resumeAt = 0;
        int tier = 1, sentTier = 1, minimumTier = 0, badSamples = 0;
        bool waiting = false, keyFrameNeeded = true;
        bool audioAllowed = false, audio = false, datagram = false;
        std::shared_ptr<squad::MediaTransport> media;
    };
    QHash<RoomSocket*, Viewer> viewers_;
    bool screenSharing_ = false, screenAudio_ = false;
    qint64 screenAudioActiveAt_ = -1;
    qint64 screenSequence_ = 0;
    qint64 screenBytesSent_ = 0;
    int slowScreenEncodes_ = 0;
    qint64 mediaBusyUntil_ = 0;
    bool mediaOverloaded() const;
    void acceptViewer(RoomSocket* socket, int minimumTier, bool audioAllowed, bool audio, bool udp);
    bool receivesScreenAudio(const Peer& peer) const;
    void readViewer(RoomSocket* socket);
    void finishScreen(RoomSocket* socket, qint64 serial, int decode, bool lost = false);
    void receiveScreenDatagram(Client& client, const QByteArray& bytes);
    void viewerMessage(RoomSocket* socket, const QJsonObject& message);
    void pumpScreen(RoomSocket* socket);
    void closeViewers(const QString& id = {});
    void connectScreen(Client& client);
    void closeScreen(Client& client);
    void receiveScreen(Client& client, const QJsonObject& message);
    QString musicName_;
    QString musicState_;
    bool musicActive_ = false;
    bool botSleeping_ = false;
    qint64 botLastActive_ = 0;
    std::shared_ptr<Relay> musicRelay_;
    struct Attempt final { int count = 0; qint64 next = 0; };
    struct Host final { QString name; QString address; quint16 port = 0; qint64 seen = 0; bool direct = false; bool scanned = false; QString deviceId; bool fresh = true; };
    bool setStatus(QString text, bool result = true);
    bool setControlStatus(QString text, bool result = true);
    bool persist(const QSet<QString>& approved, const QHash<QString, Attempt>& attempts, bool requestsAllowed,
                 const QHash<QString, QString>& pins, const QJsonObject& control, const QJsonObject& security,
                 const QJsonObject* channels = nullptr);
    bool beginJoin(const QString& hostId, const QString& address, int port, bool automatic);
    bool leaveChannel(bool pauseAutoJoin);
    void tryAutoJoin();
    void advanceAutoJoin(bool pause);
    bool rememberChannel(Client& client, const QJsonObject& roster);
    enum class AddressAction { Join, Browse, Door, Approve, Pair };
    static QString parseEndpoint(const QString& text, QString& host, int& port, bool& explicitPort);
    QPointer<QObject> addressLookup_;
    QStringList invitationRoutes_;
    QString cachedPublicAddress_;
    qint64 publicAddressUntil_ = 0;
    bool accessAddress(const QString& endpoint, AddressAction action);
    QVariantMap encodeInvitation(const QString& hostId, const QStringList& endpoints) const;
    bool checkAddress(AddressAction action, const QString& invitedDevice, const QString& invitedChannel,
                      const QString& meeting, QStringList routes);
    void finishDirect(bool notify=true);
    void endMembership(const Peer& peer);
    qint64 officeLastSync_ = 0, officeLocalEpoch_ = 0;
    QJsonArray officeSky_;
    static constexpr int petCount=8;
    quint32 officeLayoutRevision_ = 0;
    void updateBedRest();
    bool officeMovementPending_ = false;
    // The device owns one floor plan. Indices only exist in the live plan.
    QString createOwnedChannel(const QString& name, const QJsonObject& layout);
    const QJsonArray& officePlan();
    bool storeRooms(const QJsonArray& rooms, int first, int second = -1);
    void rebuildPlan(bool removed=false);
    bool sendPlan(RoomSocket* socket, QJsonObject envelope, bool accessChange = false);
    void refreshOfficeAccess();
    void refreshBoard();
    QJsonArray officePlan_;
    QJsonArray officeTrips_;
    qint64 nextPetStroke_[petCount]{};
    qint64 petReactionAt_[petCount]{};
    QJsonArray petTrip(int index,int kind,int room,qint64 now,int lure=-1,bool detour=false);
    void refreshPets(qint64 now,int editedRoom=-1);
    void sendPet(int index,const QJsonArray& row);
    QString officeCity_;
    qint64 nextWeather_=0, nextPhoto_=0, photoBackoff_=0;
    QPointer<QObject> weatherJob_, photoJob_;
    bool tvVisible_=false;
    int photoIndex_=-1, fetchingPhoto_=-1;
    QSet<int> visibleFrames_;
    QHash<int,qint64> retryPhoto_;
    QVariantMap officePictures_;
    QString officePhoto_;
    void refreshOfficeMedia();
    void syncOfficeClock();
    static QJsonArray officeLimits();
    void openOffice(RoomSocket* socket);
    quint16 nextOfficeHandle_ = 0;
    QTimer snapshotTimer_;
    bool deferMotion(const RoomSocket* socket);
    void flushMotion();
    void sendOfficePositions(RoomSocket* refresh = nullptr);
    void publishOffice(const QJsonObject& data, const QSet<int>& audience = {});
    bool editOffice(RoomSocket* socket, const QJsonObject& action);
    bool receiveOffice(Client& client, const QJsonObject& data);
    bool receivePlanPart(Client& c, const QByteArray& body);
    bool saveExtension(const QString& key, const QJsonValue& value);
    bool managesRooms(const QString& id) const;
    bool ownsRooms(const QString& id) const;
    QString meetingToken() const;
    QVariantMap managementFor(const QString& actor) const;
    static bool permitsManagement(const QVariantMap& rights, const QString& action, bool remote = false);
    bool roomPermission(const QString& actor, const QString& permission) const;
    bool applyManagement(const QString& actor, const QString& action, const QString& value);
    bool changePassword(const QString& password, const QString& actor);
    void publishManagement();
    bool managementQueued_ = false;
    QString headlessOwner_;
    void finishPeer(RoomSocket* socket);
    void applyDecision(const QString& peerId, bool allow);
    bool disconnectMember(const QString& peerId, const QString& reason);
    bool persistControl(const QJsonObject& control);
    void updateControlIntent();
    bool startControl(const QString& id, const QString& address, quint16 port, const QString& name, bool pairing = true);
    bool receiveRemoteOffer(const QString& id, bool allowed, bool available = true);
    void publishRemoteAvailability();
    void connectControl();
    void closeControl();
    void clearRemoteView();
    void blockControl(QString reason, bool revoked = false);
    void controlMessage(const QJsonObject& message);
    void sendControlState();
    void sendRemoteView(RoomSocket* socket = nullptr, bool gameOnly = false, bool officeOnly = false);
    qint64 remoteOfficeEpoch_ = 0;
    bool officeUpdateQueued_ = false;
    void sendSnapshot(RoomSocket* socket, const QByteArray& bytes);
    void sendSnapshotChunk(RoomSocket* socket);
    void acknowledgeSnapshot(RoomSocket* socket, const QJsonObject& message);
    void sendRoster(RoomSocket* socket, QJsonObject roster, QByteArray bytes = {});
    bool applyRemoteView(const QByteArray& bytes);
    bool receiveImage(const QJsonObject& payload);
    bool sendImageRequest(const QString& hash, qint64 offset);
    void sendRemoteImage(RoomSocket* socket);
    bool acceptControlState(RoomSocket* socket, const QJsonObject& message);
    bool handleRemoteAction(RoomSocket* socket, const QJsonObject& message);
    void acceptConnection(RoomSocket* socket);
    void acceptPeer(RoomSocket* socket);
    QPair<qint64, int> countRequest(const QString& key, qint64 now);
    void admitPeer(RoomSocket* socket);
    void requirePassword(RoomSocket* socket, qint64 retryMs = 0, bool busy = false);
    void checkPassword(RoomSocket* socket, const QJsonObject& message);
    bool hashPassword(QByteArray password, QByteArray salt, std::function<void(QByteArray, QString)> completion);
    QByteArray passwordContext(const QString& host) const;
    bool savePassword(Client& client, const QString& password, bool remember);
    void readPeer(RoomSocket* socket);
    void hostMessage(RoomSocket* socket, const QJsonObject& message, const QByteArray& sealed = {});
    void sampleAudioLink(RoomSocket* socket, int condition);
    void startMedia(RoomSocket* socket);
    void startMedia(Client& client);
    void markActive(Peer& peer);
    void hostAudio(RoomSocket* socket, const QByteArray& packet, int missing = 0, bool reliable = false);
    void relayAudio(RoomSocket* socket, const QByteArray& packet, bool screenAudio = false, int missing = 0, bool reliable = false);
    void clientMessage(Client& client, const QJsonObject& message, const QByteArray& sealed = {});
    void connectClient(Client& client);
    void closeClient(Client& client);
    void sendPresence();
    void broadcastRoster();
    bool hostChat(RoomSocket* socket, const QJsonObject& message, const QByteArray& sealed = {});
    bool clientChat(Client& client, const QJsonObject& message, const QByteArray& sealed = {});
    bool requestHistory(Client& client, const QString& direction, qint64 target = 0);
    void trimHistory(Client& client, bool older);
    void rotateChatKey();
    void sendChatKey(RoomSocket* socket);
    static bool writeSealed(RoomSocket* socket, const QJsonObject& payload, const QString& epoch,
                            const QByteArray& key, const QByteArray& context, bool binary, bool motionZip=false);
    bool writeChat(RoomSocket* socket, const QJsonObject& payload, const QString& conversation = {});
    void retryChat(Client& client);
    void publishChat(const QJsonObject& record);
    void publishMembership(const QString& kind, const QString& member, const QString& name);
    bool publishSystem(const QString& text, const QJsonObject& event);
    [[nodiscard]] QVariantMap hostBot() const;
    bool visibleImage(const QString& hash) const;
    void downloadImage();
    bool hostImage(RoomSocket* socket, const QJsonObject& payload, qint64 now, ChatHistory* store = nullptr, const QString& conversation = {});
    static constexpr qsizetype maximumSnapshot = 2 * 1024 * 1024;
    static constexpr int maximumWindowMessages = 160;
    static constexpr qsizetype maximumWindowBytes = 512 * 1024;
    static constexpr qsizetype snapshotChunkSize = 16384;
    static constexpr qsizetype maximumFrame = RoomSocket::maximumFrame;
    // Reserve room for the host and a full frame alongside maximum-size profiles.
    static constexpr qsizetype maximumRosterPeers = (maximumSnapshot - maximumFrame) / 2048 - 1;
    static bool parseCapabilities(const QJsonObject& message, QSet<QString>* negotiated = nullptr);
    static bool validMessageType(const QString& type);
    static bool validEndpointHost(const QString& value);
    static void connectEndpoint(RoomSocket* socket, const QString& host, quint16 port, QAbstractSocket::NetworkLayerProtocol protocol);
    static bool addressConnectionFailure(QAbstractSocket::SocketError error, const RoomSocket* socket);
    static QJsonObject withCapabilities(QJsonObject message);
    static QString canonicalEndpointHost(const QString& value);
    static QString endpointKey(const QString& host, quint16 port);
    static bool validPresenceDetails(const QJsonObject& message);
    static bool displayName(const QJsonValue& value);
    static bool writeMessage(RoomSocket* socket, const QJsonObject& message);
    static bool writeEncodedMessage(RoomSocket* socket, const QByteArray& encoded);
    static bool readMessages(RoomSocket* socket, QByteArray& buffer,
                             const std::function<void(const QJsonObject&)>& receive,
                             const std::function<void(const QByteArray&)>& binary = {});
    static bool unknownMessageType(const QString& type);
    static bool validId(const QString& value);
    static bool validMembers(const QJsonValue& value);
    static bool localAddress(const QHostAddress& address);
    VoiceSession& session_;
    QString storageFile_;
    QString hostName_;
    QString channelName_ = "My channel";
    QString botName_ = "System";
    int configuredPort_ = defaultPort;
    int messageLifetimeDays_ = 1;
    std::optional<TlsIdentity> identity_;
    std::function<qint64()> clock_;
    RoomListener server_;
    // Owns discovery sockets, interface membership and bounded scan work.
    // Admission and channel-directory validation remain with the channel.
    class Discovery final : public QObject {
    public:
        explicit Discovery(LocalChannel& owner);
        ~Discovery() override;
        bool start();
        bool search(bool enabled);
        void clearSearch();
        void announce();
        QHash<QString, Host> hosts;
        QString error;
        bool searching = false;
    private:
        struct Target final { QString address; quint16 port = 0; };
        struct Probe final { Target target; QByteArray buffer; };
        QList<Target> targets() const;
        void pump();
        void finishProbe(RoomSocket* socket);
        void receive();
        LocalChannel& owner_;
        QUdpSocket socket_;
        QList<QNetworkInterface> interfaces_;
        QTimer heartbeat_;
        QList<Target> queue_;
        QHash<RoomSocket*, Probe> probes_;
    } discovery_{*this};
    bool hostGameAction(RoomSocket* socket, const QJsonObject& command);
    bool applyGame(Client& client, const QJsonObject& state, const QString& removed = {}, bool invitation = false);
    static std::optional<QJsonObject> gameDelta(const QJsonObject& before, const QJsonObject& after);
    static QJsonObject mergeGameDelta(const QJsonObject& before, const QJsonObject& delta);
    static bool validGameState(const QJsonObject& state);
    void sendGames(RoomSocket* socket);
    bool occupiedGame(const QString& identity) const;
    void publishGame(const QString& id, RoomSocket* actor = nullptr, const QString& receipt = {}, RoomSocket* only = nullptr);
    void endGames(const QString& identity, const QString& reason);
    void refreshComputerTimer();
    void playComputers();
    QString pendingGameHost_, pendingGameRequest_;
    QVariantMap detachedGame_;
    QHash<QString, ChannelGame> hostGames_;
    QHash<QString, qint64> computerDue_;
    QTimer computerTimer_;
    QTimer controlTimer_;
    QTimer maintenanceTimer_;
    QTimer autoJoinTimer_;
    std::unique_ptr<ChatHistory> history_;
    QByteArray hostChatKey_;
    QString hostChatEpoch_;
    QString chatError_;
    QHash<QString, QPair<qint64, int>> chatWindows_;
    QStringList imageQueue_;
    QString downloadingImage_;
    QByteArray downloadedImage_;
    QCache<QString, QByteArray> imageCache_{32 * 1024 * 1024};
    int imageRevision_ = 0;
    QElapsedTimer controlClock_;
    qint64 controlReply_ = 0;
    qint64 controlAckRevision_ = -1;
    QHash<RoomSocket*, Peer> peers_;
    QJsonObject pendingDepartureReasons_;
    // Only a presentation hint for offline entries during this host session.
    struct LastVisit { QString name; bool kicked = false; };
    QHash<QString,LastVisit> lastVisits_;
    QSet<QString> approved_;
    QHash<QString, Attempt> attempts_;
    QHash<QString, QString> endpointPins_;
    QJsonObject security_{{"verifier", ""}, {"saved", QJsonObject{}}};
    struct DoorJourney {
        QString host, device, address, destination, destinationDevice, name;
        int port = 0;
        bool returning = false;
        QJsonArray landing;
        QString door;
        [[nodiscard]] bool valid() const { return !host.isEmpty() && !device.isEmpty() && port>0; }
    };
    DoorJourney pendingJourney_, returnJourney_;
    QString portalResult_, portalStatus_;
    QString officeHost_, pendingDoor_;
    QJsonObject extensions_;
    QSet<QString> recentContacts_;
    qint64 contactsCheckedAt_ = -1;
    QThreadPool passwordWorkers_;
    int passwordChecks_ = 0;
    bool passwordBusy_ = false;
    QJsonObject control_{{"controllers", QJsonObject{}}, {"target", QJsonObject{}}, {"remoteMode", false}};
    QSet<QString> unavailableControlTargets_;
    QJsonObject savedChannels_;
    QSet<QString> pausedAutoJoin_;
    QSet<QString> triedAutoJoin_;
    bool automaticAttempt_ = false;
    QHash<QString, QPair<qint64, int>> requestWindows_;
    QPointer<RoomSocket> direct_;
    QPointer<RoomSocket> controller_;
    QByteArray controlBuffer_;
    QByteArray directBuffer_;
    QString joinedHostId_;
    QString chatHostId_;
    QHash<QString, std::shared_ptr<Client>> clients_;
    QString status_ = QStringLiteral("Network not started yet.");
    QString controlStatus_ = QStringLiteral("No remote control configured.");
    bool controlConnected_ = false;
    bool remoteAllowed_ = false;
    QVariantMap remoteView_;
    QVariantMap remoteLevels_;
    QByteArray remoteSnapshotBuffer_;
    QString remoteSnapshotId_;
    qint64 remoteSnapshotExpected_ = -1;
    QPointer<RoomSocket> remoteChatSocket_;
    QString remotePendingChat_;
    QString remotePendingHost_;
    bool controlPending_ = false;
    bool controlStopped_ = false;
    bool requestsAllowed_ = true;
    bool hosting_ = false;
    bool initializing_ = false;
    bool hostOnly_ = false;
    bool rosterPending_ = false;
    bool remoteViewPending_ = false;
};
