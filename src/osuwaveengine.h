#include "osudetector.h"
#pragma once
#include <QObject>
#include <QTimer>
#include <QProcess>
#include <QNetworkAccessManager>
#include <QVariantList>
#include <QHash>
#include <QSet>
#include <QVector>
#include <QQmlEngine>
#include <memory>

struct DiscordRuntime;

struct MapInfo {
    QString title;
    QString artist;
    QString version;
    QString coverVal;
    QString mapUrl;
    QString coverUrl;
};

class OsuWaveEngine : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString playerBus READ playerBus NOTIFY metadataChanged)
    Q_PROPERTY(QString playerName READ playerName NOTIFY metadataChanged)
    Q_PROPERTY(QString playerSource READ playerSource NOTIFY metadataChanged)
    Q_PROPERTY(QString title READ title NOTIFY metadataChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY metadataChanged)
    Q_PROPERTY(QString artUrl READ artUrl NOTIFY metadataChanged)
    Q_PROPERTY(QString status READ status NOTIFY metadataChanged)
    Q_PROPERTY(double positionSec READ positionSec NOTIFY positionChanged)
    Q_PROPERTY(double lengthSec READ lengthSec NOTIFY metadataChanged)
    Q_PROPERTY(QVariantList bars READ bars NOTIFY barsChanged)
    Q_PROPERTY(QString osuClient READ osuClient NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapTitle READ osuMapTitle NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapName READ osuMapName NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapArtist READ osuMapArtist NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapDiff READ osuMapDiff NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapMeta READ osuMapMeta NOTIFY osuStateChanged)
    Q_PROPERTY(QString osuMapArt READ osuMapArt NOTIFY osuStateChanged)
    Q_PROPERTY(bool osuPlaying READ osuPlaying NOTIFY osuStateChanged)
    Q_PROPERTY(bool osuPaused READ osuPaused NOTIFY osuStateChanged)
    Q_PROPERTY(double osuPosSec READ osuPosSec NOTIFY osuPosChanged)
    Q_PROPERTY(double osuLenSec READ osuLenSec NOTIFY osuStateChanged)
    Q_PROPERTY(QString sysStatsText READ sysStatsText NOTIFY sysStatsChanged)
    Q_PROPERTY(QString lang READ lang WRITE setLang NOTIFY langChanged)
    Q_PROPERTY(bool crosshairFeatureEnabled READ crosshairFeatureEnabled WRITE setCrosshairFeatureEnabled NOTIFY crosshairFeatureChanged)
    Q_PROPERTY(bool crosshairAutoActive READ crosshairAutoActive NOTIFY crosshairAutoChanged)
    Q_PROPERTY(bool rmbPressed READ rmbPressed NOTIFY rmbPressedChanged)
    Q_PROPERTY(QString gameMarginsJson READ gameMarginsJson WRITE setGameMarginsJson NOTIFY gameMarginsChanged)
    Q_PROPERTY(int activeGameTopMargin READ activeGameTopMargin NOTIFY gameMarginsChanged)
    Q_PROPERTY(QString crosshairProcessList READ crosshairProcessList WRITE setCrosshairProcessList NOTIFY crosshairAutoChanged)
    Q_PROPERTY(QString crosshairHotkey READ crosshairHotkey WRITE setCrosshairHotkey NOTIFY crosshairHotkeyChanged)
    Q_PROPERTY(QString processListText READ processListText NOTIFY sysStatsChanged)
    Q_PROPERTY(QString sysComponentsJson READ sysComponentsJson NOTIFY sysStatsChanged)
    Q_PROPERTY(QVariantList sysComponents READ sysComponents NOTIFY sysStatsChanged)
    Q_PROPERTY(QVariantList sysProcesses READ sysProcesses NOTIFY sysStatsChanged)
    Q_PROPERTY(QString sysSummaryJson READ sysSummaryJson NOTIFY sysStatsChanged)
        Q_PROPERTY(bool keysFeatureEnabled READ keysFeatureEnabled WRITE setKeysFeatureEnabled NOTIFY keysStateChanged)
    Q_PROPERTY(bool keysAlwaysActive READ keysAlwaysActive WRITE setKeysAlwaysActive NOTIFY keysStateChanged)
    Q_PROPERTY(QString keysProcessList READ keysProcessList WRITE setKeysProcessList NOTIFY keysStateChanged)
    Q_PROPERTY(QString keysBindingsJson READ keysBindingsJson WRITE setKeysBindingsJson NOTIFY keysStateChanged)
    Q_PROPERTY(bool keysCountEnabled READ keysCountEnabled WRITE setKeysCountEnabled NOTIFY keysStateChanged)
    Q_PROPERTY(bool keysAutoActive READ keysAutoActive NOTIFY keysStateChanged)
    Q_PROPERTY(QString keysStateJson READ keysStateJson NOTIFY keysStateChanged)
    Q_PROPERTY(QVariantList keysState READ keysState NOTIFY keysStateChanged)
    Q_PROPERTY(int keysKps READ keysKps NOTIFY keysStateChanged)
    Q_PROPERTY(double keysInMs READ keysInMs NOTIFY keysStateChanged)
    Q_PROPERTY(double keysAvgMs READ keysAvgMs NOTIFY keysStateChanged)
    Q_PROPERTY(bool uiWindowsLoaded READ uiWindowsLoaded WRITE setUiWindowsLoaded NOTIFY sysStatsChanged)
    Q_PROPERTY(bool showOsuPP READ showOsuPP WRITE setShowOsuPP NOTIFY osuPPChanged)
    Q_PROPERTY(QString tosuStatus READ tosuStatus NOTIFY tosuStatusChanged)
    Q_PROPERTY(bool osuLiveActive READ osuLiveActive NOTIFY osuLivePPChanged)
    Q_PROPERTY(bool osuLivePPReady READ osuLivePPReady NOTIFY osuLivePPChanged)
    Q_PROPERTY(bool osuLivePaused READ osuLivePaused NOTIFY osuLivePPChanged)
    Q_PROPERTY(double osuLivePP READ osuLivePP NOTIFY osuLivePPChanged)
    Q_PROPERTY(double osuLiveFCPP READ osuLiveFCPP NOTIFY osuLivePPChanged)
    Q_PROPERTY(double osuLiveAcc READ osuLiveAcc NOTIFY osuLivePPChanged)
    Q_PROPERTY(int osuLiveCombo READ osuLiveCombo NOTIFY osuLivePPChanged)
    Q_PROPERTY(int osuLiveMaxCombo READ osuLiveMaxCombo NOTIFY osuLivePPChanged)
    Q_PROPERTY(int osuLiveScore READ osuLiveScore NOTIFY osuLivePPChanged)
    Q_PROPERTY(QString osuLiveMods READ osuLiveMods NOTIFY osuLivePPChanged)
    Q_PROPERTY(double osuLiveStars READ osuLiveStars NOTIFY osuLivePPChanged)
    Q_PROPERTY(bool muteDiscordOnOsu READ muteDiscordOnOsu WRITE setMuteDiscordOnOsu NOTIFY discordMuteChanged)
    Q_PROPERTY(bool osuDiscordMuted READ osuDiscordMuted NOTIFY discordMuteChanged)
    Q_PROPERTY(bool discordAuthorized READ discordAuthorized NOTIFY discordAuthChanged)
    Q_PROPERTY(bool discordAuthorizing READ discordAuthorizing NOTIFY discordAuthChanged)
    Q_PROPERTY(QString discordAuthError READ discordAuthError NOTIFY discordAuthChanged)
    Q_PROPERTY(bool discordRpcEnabled READ discordRpcEnabled WRITE setDiscordRpcEnabled NOTIFY discordRpcChanged)
    Q_PROPERTY(QString discordRpcOrderJson READ discordRpcOrderJson WRITE setDiscordRpcOrderJson NOTIFY discordRpcChanged)
    Q_PROPERTY(bool discordRpcShowLinks READ discordRpcShowLinks WRITE setDiscordRpcShowLinks NOTIFY discordRpcChanged)
    Q_PROPERTY(bool discordRpcShowTimeline READ discordRpcShowTimeline WRITE setDiscordRpcShowTimeline NOTIFY discordRpcChanged)
    Q_PROPERTY(QString discordRpcSourceIcon READ discordRpcSourceIcon NOTIFY discordRpcChanged)
    Q_PROPERTY(QString miniStickerUrl READ miniStickerUrl WRITE setMiniStickerUrl NOTIFY discordRpcChanged)
    Q_PROPERTY(QString discordRpcState READ discordRpcState NOTIFY discordRpcChanged)
    Q_PROPERTY(QString discordRpcError READ discordRpcError NOTIFY discordRpcChanged)
    Q_PROPERTY(bool discordRpcImageUploading READ discordRpcImageUploading NOTIFY discordRpcChanged)
    Q_PROPERTY(QString discordRpcImageError READ discordRpcImageError NOTIFY discordRpcChanged)

public:
    explicit OsuWaveEngine(QObject *parent = nullptr);
    ~OsuWaveEngine() override;

    QString playerBus() const { return m_playerBus; }
    QString playerName() const { return m_activePlayerName; }
    QString playerSource() const { return m_activePlayerSource; }
    QString title() const { return m_title; }
    QString artist() const { return m_artist; }
    QString artUrl() const { return m_artUrl; }
    QString status() const { return m_status; }
    double positionSec() const { return m_positionSec; }
    double lengthSec() const { return m_lengthSec; }
    QVariantList bars() const { return m_bars; }
    QString osuClient() const { return m_osuClient; }
    QString osuMapTitle() const { return m_osuMapTitle; }
    QString osuMapName() const { return m_osuMapName; }
    QString osuMapArtist() const { return m_osuMapArtist; }
    QString osuMapDiff() const { return m_osuMapDiff; }
    QString osuMapMeta() const { return m_osuMapMeta; }
    QString osuMapArt() const { return m_osuMapArt; }
    bool osuPlaying() const { return m_osuPlaying; }
    bool osuPaused() const { return m_osuPaused; }
    double osuPosSec() const { return m_osuPosSec; }
    double osuLenSec() const { return m_osuLenSec; }
    QString sysStatsText() const { return m_sysStatsText; }
    QString lang() const { return m_lang; }
    void setLang(const QString &l) { if (m_lang != l) { m_lang = l; emit langChanged(); refreshSysStats(); } }

    bool crosshairFeatureEnabled() const { return m_crosshairFeatureEnabled; }
    void setCrosshairFeatureEnabled(bool en);
    bool crosshairAutoActive() const { return m_crosshairAutoActive; }
    bool rmbPressed() const { return m_rmbPressed; }
    QString gameMarginsJson() const { return m_gameMarginsJson; }
    void setGameMarginsJson(const QString &json);
    int activeGameTopMargin() const { return m_activeGameTopMargin; }
    QString crosshairProcessList() const { return m_crosshairProcessList; }
    void setCrosshairProcessList(const QString &list);
    QString crosshairHotkey() const { return m_crosshairHotkey; }
    void setCrosshairHotkey(const QString &hk);
        bool keysFeatureEnabled() const { return m_keysFeatureEnabled; }
    void setKeysFeatureEnabled(bool v);
    bool keysAlwaysActive() const { return m_keysAlwaysActive; }
    void setKeysAlwaysActive(bool v);
    QString keysProcessList() const { return m_keysProcessList; }
    void setKeysProcessList(const QString &v);
    QString keysBindingsJson() const { return m_keysBindingsJson; }
    void setKeysBindingsJson(const QString &v);
    bool keysCountEnabled() const { return m_keysCountEnabled; }
    void setKeysCountEnabled(bool v);
    bool keysAutoActive() const { return m_keysAutoActive; }
    QString keysStateJson() const { return m_keysStateJson; }
    QVariantList keysState() const { return m_keysState; }
    int keysKps() const { return m_keysKps; }
    double keysInMs() const { return m_keysInMs; }
    double keysAvgMs() const { return m_keysAvgMs; }
    Q_INVOKABLE void resetKeysCounts();
    Q_INVOKABLE QString loadConfigJson();
    Q_INVOKABLE void saveConfigJson(const QString &json);
public:
    QString processListText() const { return m_processListText; }
    QString sysComponentsJson() const { return m_sysComponentsJson; }
    QVariantList sysComponents() const { return m_sysComponents; }
    QVariantList sysProcesses() const { return m_sysProcesses; }
    QString sysSummaryJson() const { return m_sysSummaryJson; }
    bool uiWindowsLoaded() const { return m_uiWindowsLoaded; }
    void setUiWindowsLoaded(bool v) { if (m_uiWindowsLoaded != v) { m_uiWindowsLoaded = v; refreshSysStats(); } }

    bool showOsuPP() const { return m_showOsuPP; }
    void setShowOsuPP(bool v);
    QString tosuStatus() const { return m_tosuStatus; }
    bool osuLiveActive() const { return m_osuLiveActive; }
    bool osuLivePPReady() const { return m_osuLivePPReady; }
    bool osuLivePaused() const { return m_osuLivePaused; }
    double osuLivePP() const { return m_osuLivePP; }
    double osuLiveFCPP() const { return m_osuLiveFCPP; }
    double osuLiveAcc() const { return m_osuLiveAcc; }
    int osuLiveCombo() const { return m_osuLiveCombo; }
    int osuLiveMaxCombo() const { return m_osuLiveMaxCombo; }
    int osuLiveScore() const { return m_osuLiveScore; }
    QString osuLiveMods() const { return m_osuLiveMods; }
    double osuLiveStars() const { return m_osuLiveStars; }
    bool muteDiscordOnOsu() const { return m_muteDiscordOnOsu; }
    void setMuteDiscordOnOsu(bool v);
    bool osuDiscordMuted() const { return m_osuDiscordMuted; }
    bool discordAuthorized() const { return m_discordAuthorized; }
    bool discordAuthorizing() const { return m_discordAuthorizing; }
    QString discordAuthError() const { return m_discordAuthError; }
    bool discordRpcEnabled() const { return m_discordRpcEnabled; }
    void setDiscordRpcEnabled(bool v);
    QString discordRpcOrderJson() const { return m_discordRpcOrderJson; }
    void setDiscordRpcOrderJson(const QString &v);
    bool discordRpcShowLinks() const { return m_discordRpcShowLinks; }
    void setDiscordRpcShowLinks(bool v);
    bool discordRpcShowTimeline() const { return m_discordRpcShowTimeline; }
    void setDiscordRpcShowTimeline(bool v);
    QString miniStickerUrl() const { return m_miniStickerUrl; }
    void setMiniStickerUrl(const QString &v);
    QString discordRpcSourceIcon() const { return m_rpcSourceIconUrl; }
    QString discordRpcState() const { return m_discordRpcState; }
    QString discordRpcError() const { return m_discordRpcError; }
    bool discordRpcImageUploading() const { return !m_rpcImageUploads.isEmpty(); }
    QString discordRpcImageError() const { return m_discordRpcImageError; }
    Q_INVOKABLE void authorizeDiscord();
    Q_INVOKABLE void logoutDiscord();
    Q_INVOKABLE void configureOsuPP(bool enabled);
    Q_INVOKABLE void shutdown();

    Q_INVOKABLE void playPause();
    Q_INVOKABLE void nextTrack();
    Q_INVOKABLE void previousTrack();
    Q_INVOKABLE void seekTo(double seconds);
    Q_INVOKABLE void configureCava(bool enabled, int fps, int bars, bool monstercat,
                                   bool waves, int noise, int lowFreq, int highFreq, int sens);
    Q_INVOKABLE void configureOsuDetect(bool detectClient, bool showMap, bool autoPause);
    Q_INVOKABLE void refreshSysStats();
    Q_INVOKABLE void restartCava();
    Q_INVOKABLE void captureBaseMemory();
    Q_INVOKABLE void setSettingsOpen(bool open);

signals:
    void metadataChanged();
    void positionChanged();
    void barsChanged();
    void osuStateChanged();
    void osuPosChanged();
    void sysStatsChanged();
    void langChanged();
    void crosshairFeatureChanged();
    void crosshairAutoChanged();
    void rmbPressedChanged();
    void gameMarginsChanged();
    void keysStateChanged();
    void crosshairHotkeyChanged();
    void toggleCrosshairRequested();
    void osuPPChanged();
    void tosuStatusChanged();
    void osuLivePPChanged();
    void discordMuteChanged();
    void discordAuthChanged();
    void discordRpcChanged();

private slots:
    void pollMpris();
    void readCavaOutput();
    void restartCavaProcess();
    void writeCavaConfig(int fps);
    void pollTosu();

private:
    QString findBestMprisService(bool &isOsuWave, QString &identity, QString &source);
    void clearPlayerState();
    QString resolveCover(const QString &artist, const QString &title);
    QString resolveCoverByVal(const QString &val);
    QString fetchRemoteArt(const QString &urlStr);
    void rebuildLibraryIndex();
    void downloadBeatmapCover(const QString &setId, const QString &destPath);
    void pollOsuGame();
    void ensureTosuConfig();
    QString findTosuBinary() const;
    QString bundledTosuPath() const;
    void startTosuIfNeeded();
    void startTosuInstall();
    void extractTosuArchive(const QString &archivePath);
    void stopOwnedTosu();
    void updateTosuStatus(const QString &status);
    void parseTosuResponse(const QByteArray &data);
    void resetOsuLivePP(bool notify);
    void setupDiscord();
    void shutdownDiscord();
    void updateDiscordMute(bool wantMute);
    void reconcileDiscordMute(bool force);
    void enqueueDiscordMuteJob(int kind, const QString &token, bool originalMute, bool originalDeaf);
    void handleDiscordResult(int kind, int status, bool originalMute, bool originalDeaf,
                             bool resultMute, bool resultDeaf, const QString &token,
                             const QString &error, int generation);
    void handleDiscordAuthFailure(const QString &error);
    void startDiscordTokenExchange(const QString &code);
    void loadDiscordMuteState();
    void saveDiscordMuteState(bool originalMute, bool originalDeaf);
    void clearDiscordMuteState();
    QString discordMuteStatePath() const;
    QString discordErrorText(int status, const QString &fallback) const;
    void raiseDiscordWindow();
    void refreshDiscordRpc();
    void clearDiscordRpcPresence();
    void pollDiscordRpcState();
    QString resolveRpcImageSource(const QString &src, bool &pending);
    QString resolveRpcCoverUrl(bool &pending);
    QString ensureRpcSourceIcon(const QString &source);
    QString rpcLocalFilePath(const QString &src) const;
    void startRpcImageUpload(const QString &cacheKey, const QString &localPath);
    void startRpcImageDownload(const QString &cacheKey, const QString &url);
    void loadRpcImageCache();
    void saveRpcImageCache();
    static QStringList parseRpcOrder(const QString &json);
    static QString truncatePresenceText(const QString &s, int maxLen);
    static QString normalizeKey(const QString &s);

    QTimer m_pollTimer;
    QTimer m_cavaRestartDebounce;
    QProcess *m_cavaProc = nullptr;
    QNetworkAccessManager m_nam;

    QString m_playerBus;
    QString m_title = QStringLiteral("osu!wave");
    QString m_artist;
    QString m_artUrl;
    QString m_status = QStringLiteral("Stopped");
    double m_positionSec = 0.0;
    double m_lengthSec = 0.0;
    QVariantList m_bars;

    QString m_osuClient;
    QString m_osuMapTitle;
    QString m_osuMapName;
    QString m_osuMapArtist;
    QString m_osuMapDiff;
    QString m_osuMapMeta;
    QString m_osuMapArt;
    bool m_osuPlaying = false;
    double m_osuPosSec = 0.0;
    double m_osuLenSec = 0.0;
    qint64 m_osuPlayStartMs = 0;
    qint64 m_lastAudioSoundMs = 0;
    qint64 m_lastPosTickMs = 0;
    bool m_osuPaused = false;
    QString m_lastWindowTitle;
    QString m_cachedSongsDir;
    QStringList m_songSubDirs;
    qint64 m_songDirsScanMs = 0;
    OsuDetector m_detector;
    QString m_sysStatsText;
    QString m_lang = QStringLiteral("en");
    bool m_crosshairFeatureEnabled = false;
    bool m_crosshairAutoActive = false;
    bool m_rmbPressed = false;
    QString m_gameMarginsJson;
    int m_activeGameTopMargin = -1;
    QString m_crosshairProcessList;
    QString m_crosshairHotkey = QStringLiteral("Alt+Shift+Return");
    QTimer m_hotkeyTimer;
    bool m_hotkeyWasDown = false;
    void pollCrosshairTriggers();
    void updateHotkeyTimerState();
    void parseCrosshairHotkey();
    void parseCrosshairProcessList();
    void parseKeysProcessList();
    void parseGameMarginsJson();
    bool m_hkNeedAlt = false;
    bool m_hkNeedShift = false;
    bool m_hkNeedCtrl = false;
    int m_hkMainCode = 0;
    QStringList m_crosshairTargets;
    QStringList m_keysTargets;
    struct GameMarginRule { QString proc; int margin = -1; };
    QVector<GameMarginRule> m_gameMarginRules;
    qint64 m_lastFocusCheckMs = 0;
    qint64 m_lastOsuDetectMs = 0;
    OsuState m_cachedOsuState;
    qint64 m_lastMprisScanMs = 0;
    QHash<QString, QString> m_coverCache;
    QHash<QString, QString> m_identityCache;
    QHash<QString, qint64> m_failedArtAt;
    bool m_activeIsOsuWave = false;
    QString m_activePlayerName;
    QString m_activePlayerSource;
    QString m_processListText;
    QString m_sysComponentsJson = QStringLiteral("[]");
    QVariantList m_sysComponents;
    QVariantList m_sysProcesses;
    QString m_sysSummaryJson = QStringLiteral("{}");
    bool m_uiWindowsLoaded = false;
    bool m_keysFeatureEnabled = false;
    bool m_keysAlwaysActive = false;
    QString m_keysProcessList;
    QString m_keysBindingsJson = QStringLiteral("[{\"key\":\"Z\",\"label\":\"Z\"},{\"key\":\"M\",\"label\":\"M\"},{\"key\":\"D\",\"label\":\"D\"},{\"key\":\",\",\"label\":\",\"}]");
    bool m_keysCountEnabled = true;
    bool m_keysAutoActive = false;
    QString m_keysStateJson = QStringLiteral("[]");
    QVariantList m_keysState;
    int m_keysKps = 0;
    double m_keysInMs = 0.0;
    double m_keysAvgMs = 0.0;

    struct ProcessCpuSample {
        quint64 startTimeTicks = 0;
        quint64 cpuTicks = 0;
    };
    QHash<qint64, ProcessCpuSample> m_prevProcessSamples;
    quint64 m_prevSystemTotalTicks = 0;
    quint64 m_prevSystemIdleTicks = 0;
    double m_baseSelfMb = 0.0;
    bool m_settingsOpen = false;
    bool m_detectOsuClient = true;
    QTimer m_tosuPollTimer;
    QNetworkReply *m_tosuReply = nullptr;
    QNetworkReply *m_tosuInstallApiReply = nullptr;
    QNetworkReply *m_tosuInstallZipReply = nullptr;
    QProcess *m_tosuProc = nullptr;
    bool m_tosuOwned = false;
    bool m_tosuInstalling = false;
    qint64 m_tosuInstallFailedAt = 0;
    QString m_tosuStatus;
    qint64 m_tosuLastOkMs = 0;
    qint64 m_tosuLastLaunchMs = 0;
    qint64 m_osuStoppedSinceMs = 0;
    bool m_showOsuPP = true;
    bool m_osuLiveActive = false;
    bool m_osuLivePPReady = false;
    bool m_osuLivePaused = false;
    double m_osuLivePP = 0.0;
    double m_osuLiveFCPP = 0.0;
    double m_osuLiveAcc = 0.0;
    int m_osuLiveCombo = 0;
    int m_osuLiveMaxCombo = 0;
    int m_osuLiveScore = 0;
    QString m_osuLiveMods;
    double m_osuLiveStars = 0.0;
    bool m_showOsuMap = false;
    bool m_autoPauseOnOsu = false;
    bool m_wasOsuRunning = false;

    qint64 m_libMtime = 0;
    QHash<QString, QString> m_byKey;
    QHash<QString, MapInfo> m_byFileHash;
    QSet<QString> m_activeDownloads;
    bool m_cavaEnabled = true;
    int m_cavaFps = 120;
    int m_cavaBars = 46;
    bool m_cavaMonstercat = true;
    int m_cavaNoise = 23;
    int m_cavaLowFreq = 50;
    int m_cavaHighFreq = 15000;
    int m_cavaSens = 120;
    bool m_cavaLowFps = false;
    qint64 m_cavaSilentSinceMs = 0;
    qint64 m_lastBarsEmitMs = 0;
    std::shared_ptr<DiscordRuntime> m_discord;
    QString m_discordToken;
    bool m_discordAuthorized = false;
    bool m_discordAuthorizing = false;
    QString m_discordAuthError;
    bool m_muteDiscordOnOsu = true;
    bool m_osuDiscordMuted = false;
    bool m_discordDesiredMute = false;
    bool m_discordHasOriginal = false;
    bool m_discordOriginalMute = false;
    bool m_discordOriginalDeaf = false;
    int m_discordInFlight = 0;
    qint64 m_lastDiscordAttemptMs = 0;
    int m_discordAuthGeneration = 0;

    QString m_trackUrl;
    QString m_metaArtUrl;
    QString m_rpcBookCoverUrl;
    QString m_rpcBookMapUrl;
    QString m_rpcBookMapLabel;
    QHash<QString, MapInfo> m_byKeyInfo;
    bool m_discordRpcEnabled = false;
    QString m_discordRpcOrderJson = QStringLiteral("[\"title\",\"artist\",\"player\",\"map\"]");
    bool m_discordRpcShowLinks = true;
    bool m_discordRpcShowTimeline = true;
    QString m_miniStickerUrl;
    QString m_discordRpcState = QStringLiteral("off");
    QString m_discordRpcError;
    QString m_lastPresenceJson;
    QString m_rpcPresenceContentKey;
    bool m_lastPresenceQueued = false;
    qint64 m_rpcStartSec = 0;
    QString m_rpcTrackKey;
    bool m_rpcTsPlaying = false;
    bool m_rpcSeekDirty = false;
    qint64 m_rpcLastSeekAdjustMs = 0;
    qint64 m_rpcStatePollMs = 0;
    QString m_discordRpcImageError;
    QString m_rpcSourceIconSource;
    QString m_rpcSourceIconUrl;
    QHash<QString, QString> m_rpcImageCache;
    QSet<QString> m_rpcImageUploads;
    QHash<QString, qint64> m_rpcImageFailedAt;
    QSet<QString> m_rpcImageDownloads;
    bool m_rpcImageCacheLoaded = false;
};
