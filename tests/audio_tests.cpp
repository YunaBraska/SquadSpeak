#include "audio_processor.hpp"
#include "audio_stream_recovery.hpp"
#include "audio_profiles.hpp"
#include "echo_canceller.hpp"
#include "speech_output.hpp"

#if defined(Q_OS_MACOS)
#include <CoreFoundation/CFRunLoop.h>
#elif defined(Q_OS_WIN)
#include <objbase.h>
#include <array>
#include <thread>
#include <QElapsedTimer>
#include <QThread>
#endif
#include <QtTest>
#include <QtEndian>
#include <QCryptographicHash>
#include <QTemporaryDir>
#include <algorithm>
#include <cmath>
#include <QDir>
#include <limits>
#include <numbers>
#include <random>

class AudioTests final : public QObject {
    Q_OBJECT
private slots:
    void stalledDeviceRestartsOnlyAfterMissingAudioAndStopsWithTheCall() {
        squad::AudioStreamRecovery stream;
        QVERIFY(!stream.due(12000));
        stream.opened(12000);
        for (int now=12020;now<=20000;now+=20) {
            stream.progress(now);
            QVERIFY(!stream.due(now));
        }
        QVERIFY(!stream.due(20900));
        QVERIFY(stream.due(22000));
        stream.opened(22000);
        stream.reset();
        QVERIFY(!stream.due(90000));
    }
    void retriesBackOffUntilPcmFlowsAgain() {
        squad::AudioStreamRecovery stream;
        qint64 now=0;
        for(int delay : {500,1000,2000,4000,8000,16000,30000,30000}) {
            stream.failed(now);
            QVERIFY(!stream.due(now+delay-1));
            now+=delay;
            QVERIFY(stream.due(now));
        }
        stream.opened(now);
        stream.progress(now+25);
        stream.failed(now+30);
        QVERIFY(!stream.due(now+529));
        QVERIFY(stream.due(now+530));
    }
    void filterBypassPreservesSettingsAndPcm() {
        QTemporaryDir directory;
        const auto file = directory.filePath("profiles");
        squad::InputProfile profile{6, 120, 8000, true, true};
        profile.gainEnabled = profile.highPassEnabled = profile.lowPassEnabled = profile.noiseEnabled = profile.echoEnabled = false;
        squad::AudioProfiles(file).saveInput("a", profile);
        const auto restored = squad::AudioProfiles(file).input("a");
        QCOMPARE(restored, profile);
        QVERIFY(squad::AudioProfiles(file).input("b").echoEnabled);
        squad::AudioProcessor bypass(48000, restored);
        for (int i = 0; i < 48000; ++i) {
            const std::array<float, 2> sample{float(.7 * std::sin(i * .07)), float(.3 * std::cos(i * .13))};
            QCOMPARE(bypass.filter(sample), sample);
        }
        QCOMPARE(bypass.gainDb(), 0.0);
        QCOMPARE(bypass.highPassHz(), 0.0);
        for (auto db : bypass.filterResponse()) QCOMPARE(db, 0.0);
        profile.gainEnabled = profile.highPassEnabled = profile.lowPassEnabled = profile.noiseEnabled = profile.echoEnabled = true;
        squad::AudioProfiles(file).saveInput("a", profile);
        QCOMPARE(squad::AudioProfiles(file).input("a"), profile);
        bypass.configure(profile);
        QVERIFY(bypass.highPassHz() > 0);
        QVERIFY(bypass.filterResponse() != squad::AudioProcessor(48000).filterResponse());
    }

    void individualFilterBypass_data() {
        QTest::addColumn<QString>("filter");
        QTest::addColumn<bool>("automatic");
        for (const auto* filter : {"gain", "highPass", "lowPass"})
            for (bool automatic : {false, true})
                QTest::newRow(qPrintable(QString(filter) + (automatic ? "-auto" : "-manual"))) << QString(filter) << automatic;
    }
    void individualFilterBypass() {
        QFETCH(QString, filter); QFETCH(bool, automatic);
        squad::InputProfile selected{6, 120, 8000, automatic, automatic};
        auto neutral = selected;
        if (filter == "gain") {
            selected.gainEnabled = false;
            neutral.gainDb = 0; neutral.gainAutomatic = false;
        } else if (filter == "highPass") {
            selected.highPassEnabled = false;
            neutral.highPassHz = 0; neutral.highPassAutomatic = false;
        } else {
            selected.lowPassEnabled = false;
            neutral.lowPassHz = 0;
        }
        squad::AudioProcessor bypass(48000, selected), expected(48000, neutral);
        for (int i = 0; i < 48000; ++i) {
            const std::array<float, 2> sample{float(.7 * std::sin(i * .007)), float(.3 * std::cos(i * 1.3))};
            QCOMPARE(bypass.filter(sample), expected.filter(sample));
        }
        QCOMPARE(bypass.filterResponse(), expected.filterResponse());
    }

    void stereoFiltersKeepChannelsSeparateAndUseLinkedGain() {
        squad::AudioProcessor processor(48000, {.gainDb = 6, .highPassHz = 100, .lowPassHz = 12000});
        squad::AudioProcessor left(48000, {.gainDb = 6, .highPassHz = 100, .lowPassHz = 12000});
        squad::AudioProcessor right(48000, {.gainDb = 6, .highPassHz = 100, .lowPassHz = 12000});
        for (int i = 0; i < 4800; ++i) {
            const float l = .2f * std::sin(2 * std::numbers::pi * 440 * i / 48000);
            const float r = .1f * std::sin(2 * std::numbers::pi * 1100 * i / 48000);
            const auto output = processor.filter({l, r});
            QCOMPARE(output[0], left.filter(l)); QCOMPARE(output[1], right.filter(r));
        }
        squad::AudioProcessor automatic(48000, {.gainAutomatic = true});
        for (int i = 0; i < 960; ++i) {
            const auto output = automatic.filter({1.f, -.25f});
            QVERIFY(output[0] <= .891f);
            QVERIFY(std::abs(output[0] + output[1] * 4) < .00001);
        }
    }
    void stereoEchoUsesBothChannelsWithoutChangingFrameDuration() {
        squad::EchoCanceller echo(2);
        std::vector<float> input(960), reference(960);
        for (int i = 0; i < 480; ++i) { input[i * 2] = .1f; input[i * 2 + 1] = -.2f; }
        QCOMPARE(echo.capture(input, 48000, 0, 0), input);
        echo.render(reference, 48000, 0, 0, 2);
        const auto result = echo.capture(input, 48000, 0, 0);
        QCOMPARE(result.size(), input.size());
        QVERIFY(std::all_of(result.begin(), result.end(), [](auto sample) { return std::isfinite(sample); }));
        echo.setSuppression(0);
        QCOMPARE(echo.capture(input, 48000, 20, 0), input);
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.capture(std::span(input).first(959), 48000, 0, 0));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.render(reference, 48000, 0, 0, 3));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, squad::EchoCanceller(3));
    }

    void stereoEchoReducesBothMicrophoneChannels_data() {
        QTest::addColumn<int>("renderChannels");
        QTest::newRow("mono-reference") << 1; QTest::newRow("stereo-reference") << 2;
    }
    void stereoEchoReducesBothMicrophoneChannels() {
        QFETCH(int, renderChannels);
        squad::EchoCanceller echo(2);
        std::mt19937 random(17);
        std::uniform_real_distribution<float> noise(-.3f, .3f);
        std::vector<float> reference(480 * 600 * renderChannels);
        std::array<float, 2> previous{};
        for (size_t i = 0; i < reference.size(); ++i) {
            auto& last = previous[i % renderChannels];
            last = .7f * last + .3f * noise(random); reference[i] = last;
        }
        std::array<double, 2> before{}, after{};
        for (int frame = 0; frame < 600; ++frame) {
            std::array<float, 960> capture{};
            for (int f = 0; f < 480; ++f) for (int c = 0; c < 2; ++c) {
                const int source = frame * 480 + f - 1440;
                if (source >= 0) capture[f * 2 + c] = reference[source * renderChannels + c % renderChannels] * (c == 0 ? .4f : .2f);
            }
            echo.render(std::span(reference).subspan(frame * 480 * renderChannels, 480 * renderChannels), 48000, frame * 10, 30, renderChannels);
            const auto output = echo.capture(capture, 48000, frame * 10, 0);
            QCOMPARE(output.size(), capture.size());
            if (frame >= 300) for (size_t i = 0; i < output.size(); ++i) {
                before[i % 2] += double(capture[i]) * capture[i];
                after[i % 2] += double(output[i]) * output[i];
            }
        }
        for (int c = 0; c < 2; ++c) {
            QVERIFY(before[c] > .01);
            QVERIFY2(after[c] < before[c] * .1, qPrintable(QString::number(after[c] / before[c])));
        }
    }

    void speechVoiceSelectionUsesLanguageQualityAndStableTies() {
        const auto voice = [](const char* id, const char* language, int quality) {
            return QVariantMap{{"id", id}, {"name", id}, {"language", language}, {"quality", quality}};
        };
        const auto basic = voice("gb-basic", "en-GB", 1);
        const auto enhanced = voice("us-enhanced", "en-US", 2);
        const auto premium = voice("gb-premium", "en-GB", 3);
        auto novelty = voice("novelty", "en-GB", 3); novelty.insert("novelty", true);
        auto personal = voice("personal", "en-GB", 3); personal.insert("personal", true);
        QVariantList voices{basic, enhanced, voice("de-premium", "de-DE", 3), novelty, personal};
        QCOMPARE(SpeechOutput::preferredVoice(voices, "en-GB"), enhanced);
        voices.append(premium);
        QCOMPARE(SpeechOutput::preferredVoice(voices, "en_GB"), premium);
        QCOMPARE(SpeechOutput::preferredVoice(voices, "de").value("id").toString(), "de-premium");
        QVERIFY(SpeechOutput::preferredVoice(voices, "fr").isEmpty());
        QVERIFY(SpeechOutput::preferredVoice({}, "en").isEmpty());
        QVERIFY(SpeechOutput::preferredVoice(voices, "").isEmpty());
        QVERIFY(SpeechOutput::preferredVoice({novelty, personal}, "en").isEmpty());
        const auto tie = voice("gb-premium-a", "en-GB", 3);
        QCOMPARE(SpeechOutput::preferredVoice({tie, premium}, "en-GB"), premium);
        QCOMPARE(SpeechOutput::preferredVoice({premium, tie}, "en-GB"), premium);
        // Removing a downloaded voice returns to a usable voice of the same language.
        QCOMPARE(SpeechOutput::preferredVoice({basic}, "en-GB"), basic);
        const auto simplified = voice("simplified", "zh-CN", 1);
        const auto traditional = voice("traditional", "zh-TW", 3);
        QCOMPARE(SpeechOutput::preferredVoice({traditional, simplified}, "zh-Hans"), simplified);
        QCOMPARE(SpeechOutput::preferredVoice(voices, "de", "gb-basic"), basic);
        QCOMPARE(SpeechOutput::preferredVoice(voices, "en", "novelty"), novelty);
        QVERIFY(SpeechOutput::preferredVoice(voices, "en", "personal").isEmpty());
        QVERIFY(SpeechOutput::preferredVoice(voices, "en", "not-installed").isEmpty());
        QVERIFY(SpeechOutput::preferredVoice({enhanced}, "en", "gb-basic").isEmpty());
        QCOMPARE(SpeechOutput::preferredVoice({enhanced, basic}, "en", "gb-basic"), basic);
    }

    void systemVoiceFollowsCurrentInventoryWithoutChangingTheSavedMode() {
        QVariantMap first{{"id", "voice-three"}, {"language", "de-DE"}, {"quality", 2}, {"systemDefault", true}};
        QVariantMap second{{"id", "english-premium"}, {"language", "en-GB"}, {"quality", 3}};
        QCOMPARE(SpeechOutput::preferredVoice({first, second}, "en", "system"), first);
        first["systemDefault"] = false;
        second["systemDefault"] = true;
        QCOMPARE(SpeechOutput::preferredVoice({first, second}, "de", "system"), second);
        QCOMPARE(SpeechOutput::preferredVoice({first, second}, "de", "voice-three"), first);
        QVERIFY(SpeechOutput::preferredVoice({}, "de", "system").isEmpty());
        second["personal"] = true;
        QVERIFY(SpeechOutput::preferredVoice({first, second}, "de", "system").isEmpty());
    }

    void speechProducesLocalPcmAndStopsWithoutLatePlayback_data() {
        QTest::addColumn<int>("rate");
        QTest::addColumn<QString>("language");
        QTest::addColumn<int>("channels");
        QTest::newRow("48k") << 48000 << QString{} << 1;
        QTest::newRow("44k") << 44100 << QString{} << 1;
        QTest::newRow("automatic-english") << 48000 << QString("en-GB") << 1;
        QTest::newRow("system-choice") << 48000 << QString("system") << 1;
        QTest::newRow("stereo") << 48000 << QString{} << 2;
    }
    void speechProducesLocalPcmAndStopsWithoutLatePlayback() {
        QFETCH(int, rate);
        QFETCH(QString, language);
        QFETCH(int, channels);
#ifdef Q_OS_WIN
        // A cancelled utterance can finish after its owner is destroyed.
        // The desktop apartment must outlive each individual speech object.
        APTTYPE type;
        APTTYPEQUALIFIER qualifier;
        QCOMPARE(CoGetApartmentType(&type, &qualifier), S_OK);
        QVERIFY(type == APTTYPE_MAINSTA || type == APTTYPE_STA);
#endif
        SpeechOutput speech;
        QVERIFY(!speech.active());
        QVERIFY(!speech.start("", 48000));
        QVERIFY(!speech.start(QString(401, 'a'), 48000));
        QVERIFY(!speech.start("Hello", 0));
        std::vector<float> samples(size_t(960 * channels));
        QVERIFY(!speech.mix(samples, 1, channels));
        if (!SpeechOutput::supported) {
            QVERIFY(!speech.start("Hello", 48000));
            return;
        }
        QString voice;
        if (language == "system") {
            const auto current = SpeechOutput::preferredVoice(SpeechOutput::voices(), {}, "system");
            QVERIFY2(!current.isEmpty(), "Native synthesis requires an installed non-personal system voice");
            voice = "system";
            qInfo() << "System speech voice:" << current.value("name").toString() << current.value("language").toString();
        } else if (!language.isEmpty()) {
            const auto selected = SpeechOutput::preferredVoice(SpeechOutput::voices(), language);
            voice = selected.value("id").toString();
            QVERIFY2(!voice.isEmpty(), "Install an English voice for the native synthesis contract");
            qInfo() << "Selected speech voice:" << selected.value("name").toString()
                    << selected.value("language").toString() << selected.value("quality").toInt();
        }
        QVERIFY(!speech.start("Hello", rate, "missing-voice-identifier"));
        QVERIFY(speech.start("Hello", rate, voice));
        // QtTest polls without entering the macOS run loop in offscreen
        // builds. Let AVSpeech deliver its PCM callbacks as in the GUI app.
        const auto readSpeech = [&] {
#if defined(Q_OS_MACOS)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
#endif
            std::fill(samples.begin(), samples.end(), 0);
            speech.mix(samples, 0.5, channels);
        };
        double energy = 0;
        QTRY_VERIFY_WITH_TIMEOUT(([&] {
            readSpeech();
            for (const auto value : samples) { if (!std::isfinite(value)) return false; energy += value * value; }
            if (channels == 2) for (size_t i = 0; i < samples.size(); i += 2)
                if (samples[i] != samples[i + 1]) return false;
            return energy > 0.001;
        })(), 15000);
        QTRY_VERIFY_WITH_TIMEOUT(([&] {
            readSpeech();
            return !speech.active();
        })(), 15000);
        QVERIFY(!speech.failed());
        QVERIFY(!speech.mix(samples, std::numeric_limits<double>::quiet_NaN(), channels));
        QVERIFY(speech.start("New message", 44100));
        speech.stop();
        speech.stop();
        QVERIFY(!speech.active());
        std::fill(samples.begin(), samples.end(), 0);
        QVERIFY(!speech.mix(samples, 1, channels));
        for (float value : samples) QCOMPARE(value, 0);
        // A callback may outlive cancellation and the owner. Destruction must
        // invalidate it without requiring a Qt event loop or a playback device.
        { SpeechOutput transient; QVERIFY(transient.start("Cancelled message", 48000)); }
    }

#ifdef Q_OS_WIN
    void speechFollowsTheAudioWorker() {
        // AudioModel constructs the engine on the GUI thread, then hands it
        // over to the audio worker for playback and destruction.
        bool started = false, heard = false, completed = false;
        std::thread worker([&, speech = std::make_unique<SpeechOutput>()] {
            started = speech->start("Ready", 48000);
            if (!started) return;
            QElapsedTimer timer;
            timer.start();
            std::array<float, 960> pcm{};
            while (speech->active() && timer.elapsed() < 15000) {
                pcm.fill(0);
                if (speech->mix(pcm, 1))
                    heard |= std::any_of(pcm.begin(), pcm.end(), [](float v) { return std::abs(v) > 0.001f; });
                else
                    QThread::msleep(5);
            }
            completed = !speech->active() && !speech->failed();
        });
        worker.join();
        QVERIFY(started);
        QVERIFY(heard);
        QVERIFY(completed);
    }

    void cancellingNativeSpeechLeavesTheNextNoticePlayable_data() {
        QTest::addColumn<int>("interruptAfterMs");
        QTest::newRow("immediate") << 0;
        QTest::newRow("after-5ms") << 5;
        QTest::newRow("after-20ms") << 20;
    }

    void cancellingNativeSpeechLeavesTheNextNoticePlayable() {
        QFETCH(int, interruptAfterMs);
        SpeechOutput next;
        std::vector<float> samples(960);
        for (int i = 0; i < 12; ++i) {
            SpeechOutput transient;
            QVERIFY(transient.start("This message is cancelled when its owner leaves the room.", 48000));
            QVERIFY(next.start("This notice is replaced before playback.", 44100));
            if (interruptAfterMs) QTest::qWait(interruptAfterMs);
            next.stop();
            QVERIFY(!next.active());
            QVERIFY(!next.mix(samples, 1));
        }
        QVERIFY(next.start("Ready", 48000));
        bool heard = false;
        QTRY_VERIFY_WITH_TIMEOUT(([&] {
            std::fill(samples.begin(), samples.end(), 0);
            if (next.mix(samples, 1))
                heard |= std::any_of(samples.begin(), samples.end(), [](float v) { return std::abs(v) > 0.001f; });
            return !next.active();
        })(), 15000);
        QVERIFY(!next.failed());
        QVERIFY(heard);
    }
#endif

    void legacyMasterLevelsMigrateOnceToIndependentOutputGains() {
        QTemporaryDir directory;
        const auto path = directory.filePath("audio.ini");
        {
            QSettings legacy(path, QSettings::IniFormat);
            legacy.setValue("output/61/volume", 0.4);
            legacy.setValue("output/61/musicVolume", 0.8);
        }
        {
            squad::AudioProfiles profiles(path);
            QCOMPARE(profiles.output("a"), 0.4);
            QVERIFY(std::abs(profiles.musicVolume("a") - 0.32) < 1e-12);
            QCOMPARE(profiles.notificationVolume("a"), 0.4);
            profiles.saveOutput("a", 0).saveNotificationVolume("a", 0.6);
        }
        squad::AudioProfiles restored(path);
        QCOMPARE(restored.output("a"), 0.0);
        QVERIFY(std::abs(restored.musicVolume("a") - 0.32) < 1e-12);
        QCOMPARE(restored.notificationVolume("a"), 0.6);
        restored.saveMusicVolume("a", 0.9);
        QCOMPARE(restored.notificationVolume("a"), 0.6);
        QCOMPARE(restored.output("a"), 0.0);
    }
    void musicOverridesPersistPerSourceAndOutputDevice() {
        QTemporaryDir directory;
        const auto path = directory.filePath("audio.ini");
        {
            squad::AudioProfiles profiles(path);
            profiles.saveMusicVolume("speakers", 0.3).saveMusicVolume("headphones", 0.7);
            QCOMPARE(profiles.musicVolume("speakers", "one"), 0.3);
            profiles.saveChannelMusicVolume("speakers", "one", 0)
                .saveChannelMusicVolume("speakers", "two", 0.3)
                .saveChannelMusicVolume("headphones", "one", 0.5);
        }
        squad::AudioProfiles restored(path);
        QCOMPARE(restored.musicVolume("speakers"), 0.3);
        QCOMPARE(restored.musicVolume("speakers", "one"), 0);
        QCOMPARE(restored.musicVolume("headphones", "one"), 0.5);
        QCOMPARE(restored.musicVolume("headphones", "two"), 0.7);
        restored.saveMusicVolume("speakers", 0.8);
        QCOMPARE(restored.musicVolume("speakers", "one"), 0);
        QCOMPARE(restored.musicVolume("speakers", "two"), 0.3);
        QCOMPARE(restored.musicVolume("speakers", "new"), 0.8);
        restored.saveChannelMusicVolume("speakers", "one", std::nullopt)
            .saveChannelMusicVolume("speakers", "one", std::nullopt);
        QCOMPARE(restored.musicVolume("speakers", "one"), 0.8);
        QCOMPARE(restored.musicVolume("headphones", "one"), 0.5);
        for (const auto value : {-0.1, 1.1, std::numeric_limits<double>::quiet_NaN(), std::numeric_limits<double>::infinity()})
            QVERIFY_THROWS_EXCEPTION(std::invalid_argument, restored.saveChannelMusicVolume("speakers", "two", value));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, restored.saveChannelMusicVolume({}, "two", 0.5));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, restored.saveChannelMusicVolume("speakers", {}, std::nullopt));
        QCOMPARE(restored.musicVolume("speakers", "two"), 0.3);
        QSettings raw(path, QSettings::IniFormat);
        const auto key = "output/" + QByteArray("speakers").toHex() + "/music/" + QByteArray("two").toHex();
        raw.setValue(key, "broken"); raw.sync();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, restored.musicVolume("speakers", "two"));
        restored.saveChannelMusicVolume("speakers", "two", std::nullopt);
        QCOMPARE(restored.musicVolume("speakers", "two"), 0.8);
        squad::AudioProfiles reopened(path);
        QCOMPARE(reopened.musicVolume("speakers", "one"), 0.8);
        QCOMPARE(reopened.musicVolume("speakers", "two"), 0.8);
    }

    void eventSoundAssetsAreDistinctBoundedPcm() {
        QSet<QByteArray> hashes;
        const QDir directory(":/qt/qml/SquadSpeak/ui/sounds");
        const QStringList sounds = directory.entryList({"*.wav"}, QDir::Files);
        QVERIFY(sounds.contains("message.wav"));
        QVERIFY(sounds.contains("game-triumph.wav"));
        QVERIFY(sounds.contains("office-door.wav"));
        for (const auto* cue : {"game-neon-shot", "game-evac-shot", "game-neon-hit",
                                "game-neon-shield", "game-neon-damage"})
            QVERIFY2(sounds.contains(QString::fromLatin1(cue) + ".wav"), cue);
        for (const auto& filename : sounds) {
            QFile file(directory.filePath(filename));
            const auto id = filename.chopped(4).toLatin1();
            const auto* name = id.constData();
            QVERIFY2(file.open(QIODevice::ReadOnly), name);
            const auto bytes = file.readAll();
            QVERIFY(bytes.size() >= 44);
            QCOMPARE(bytes.first(4), "RIFF"); QCOMPARE(bytes.sliced(8, 8), "WAVEfmt ");
            const auto u16 = [&](int offset) { return qFromLittleEndian<quint16>(bytes.constData() + offset); };
            const auto u32 = [&](int offset) { return qFromLittleEndian<quint32>(bytes.constData() + offset); };
            QCOMPARE(u32(4), bytes.size() - 8); QCOMPARE(u32(16), 16);
            const bool left = id.endsWith("-left"), right = id.endsWith("-right");
            const int channels = (left || right) ? 2 : 1;
            QCOMPARE(u16(20), 1); QCOMPARE(u16(22), channels); QCOMPARE(u16(34), 16);
            QVERIFY(u32(24) == 24000 || u32(24) == 48000);
            QCOMPARE(u32(28), u32(24) * 2 * channels); QCOMPARE(u16(32), 2 * channels);
            QCOMPARE(bytes.sliced(36, 4), "data"); QCOMPARE(u32(40), bytes.size() - 44);
            const QByteArrayView cue(name);
            const bool rain=cue=="office-rain";
            const bool music=cue=="game-win" || cue=="game-end" || cue=="game-triumph";
            const auto duration = double(u32(40)) / u32(28);
            QVERIFY2(duration >= (music ? 1.8 : .1) && duration <= (music ? 3.2 : rain ? 3. : .7), name);
            int peak = 0;
            double energy = 0, nearEar = 0;
            for (qsizetype offset = 44; offset + 1 < bytes.size(); offset += 2) {
                const auto sample = int(qFromLittleEndian<qint16>(bytes.constData() + offset));
                peak = std::max(peak, std::abs(sample));
                energy += double(sample) * sample;
                if (channels == 2 && (offset-44)%4 == (left ? 0 : 2)) nearEar += double(sample)*sample;
            }
            if (channels == 2) {
                QVERIFY2(nearEar > .65*energy && nearEar < .9*energy, name);
                const auto base = filename.chopped(left ? 9 : 10);
                QVERIFY(sounds.contains(base + (left ? "-right.wav" : "-left.wav")));
                QVERIFY(sounds.contains(base + ".wav"));
            }
            QVERIFY(peak > 1000 && peak < 10000);
            if (QByteArrayView(name).startsWith("office-")) {
                const auto rms=std::sqrt(energy/(u32(40)/2));
                QVERIFY2(rms>250 && rms<2200 && (rain || double(u32(40))/u32(28)<=.7),name);
            }
            if (QByteArrayView(name).startsWith("game-") || QByteArrayView(name).startsWith("piece-")) {
                const auto rms = std::sqrt(energy / (u32(40) / 2));
                // Short repeated impacts should stay below the score fanfare, including on speakers.
                QVERIFY2(rms > (music ? 1100 : 850) && rms < (music ? 1650 : 1300), name);
            }
            QCOMPARE(u16(44), 0); QCOMPARE(u16(int(bytes.size()) - 2), 0);
            hashes.insert(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256));
        }
        QCOMPARE(hashes.size(), sounds.size());
    }

    void echoDefaultsAndDeviceProfilesPersist() {
        QTemporaryDir directory;
        const auto path = directory.filePath("audio.ini");
        {
            squad::AudioProfiles profiles(path);
            QVERIFY(!profiles.echoSuppression("a"));
            profiles.saveEchoSuppression("a", 0.8).saveEchoSuppression("b", 0.0);
        }
        squad::AudioProfiles loaded(path);
        QCOMPARE(loaded.echoSuppression("a"), std::optional(0.8));
        QCOMPARE(loaded.echoSuppression("b"), std::optional(0.0));
        QVERIFY(!loaded.echoSuppression("new-device"));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, loaded.echoSuppression({}));
        for (double invalid : {-0.01, 1.01, std::numeric_limits<double>::infinity(), std::nan("")}) {
            QVERIFY_THROWS_EXCEPTION(std::invalid_argument, loaded.saveEchoSuppression("a", invalid));
            QCOMPARE(loaded.echoSuppression("a"), std::optional(0.8));
        }
        loaded.saveEchoSuppression("a", std::nullopt);
        QVERIFY(!squad::AudioProfiles(path).echoSuppression("a"));
        QCOMPARE(squad::AudioProfiles(path).echoSuppression("b"), std::optional(0.0));
        QSettings raw(path, QSettings::IniFormat);
        raw.setValue("input/61/echoCancellation", false); raw.sync();
        QCOMPARE(squad::AudioProfiles(path).echoSuppression("a"), std::optional(0.0));
        raw.setValue("input/61/echoCancellation", true); raw.sync();
        QVERIFY(!squad::AudioProfiles(path).echoSuppression("a"));
        raw.setValue("input/61/echoCancellation", "invalid"); raw.sync();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).echoSuppression("a"));
        for (const QVariant& invalid : {QVariant("invalid"), QVariant(-0.01), QVariant(1.01)}) {
            raw.setValue("input/61/echoSuppression", invalid); raw.sync();
            QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).echoSuppression("a"));
        }
        loaded.saveEchoSuppression("a", std::nullopt);
        QVERIFY(!squad::AudioProfiles(path).echoSuppression("a"));
    }

    void echoBypassReferenceLossAndResetPreserveInput() {
        const std::vector<float> samples(480, 0.125f);
        squad::EchoCanceller echo;
        QCOMPARE(echo.capture(samples, 48000, 0, 0), samples);
        echo.render(std::span(samples).first(1), 48000, 0, 20);
        QCOMPARE(echo.capture(samples, 48000, 0, 0), samples);
        echo.setSuppression(0.0).render(samples, 48000, 0, 20);
        QCOMPARE(echo.capture(samples, 48000, 0, 0), samples);
        echo.setSuppression(std::nullopt).render(samples, 48000, 10, 20);
        QCOMPARE(echo.capture(samples, 48000, 300, 0), samples);
        for (int i = 0; i < 10; ++i) {
            echo.render(samples, 48000, 400 + i, 20).reset();
            QCOMPARE(echo.capture(samples, 48000, 400 + i, 0), samples);
        }
        echo.render(samples, 48000, 600, 20);
        QCOMPARE(echo.capture(samples, 48000, 500, 0), samples);
    }

    void echoManualSuppressionControlsResidualEcho() {
        constexpr int rate = 48000, frames = 800, delay = 1440;
        std::mt19937 random(17);
        std::uniform_real_distribution<float> noise(-0.3f, 0.3f);
        std::vector<float> reference(frames * 480);
        float previous = 0;
        for (auto& sample : reference) { previous = 0.7f * previous + 0.3f * noise(random); sample = previous; }
        std::array<squad::EchoCanceller, 4> filters;
        filters[1].setSuppression(0.05);
        filters[2].setSuppression(0.5);
        filters[3].setSuppression(1.0);
        std::array<double, 4> energy{};
        for (int frame = 0; frame < frames; ++frame) {
            const auto offset = frame * 480;
            std::array<float, 480> capture{};
            for (int i = 0; i < 480; ++i)
                if (offset + i >= delay)
                    capture[i] = std::clamp(reference[size_t(offset + i - delay)] * 0.8f, -0.035f, 0.035f);
            for (size_t n = 0; n < filters.size(); ++n) {
                if (n == 2) filters[n].setSuppression(0.5);
                filters[n].render(std::span(reference).subspan(offset, 480), rate, frame * 10, 30);
                const auto output = filters[n].capture(capture, rate, frame * 10, 0);
                QCOMPARE(output.size(), capture.size());
                for (const auto value : output) {
                    QVERIFY(std::isfinite(value));
                    if (frame >= 400) energy[n] += value * value;
                }
            }
        }
        qInfo() << "residual energy: auto, low, medium, high" << energy;
        QVERIFY(energy[1] > 0);
        QVERIFY(energy[3] < energy[1] * 0.85);
        QVERIFY(energy[2] < energy[1]);
        QCOMPARE(energy[0], energy[2]);

        const std::vector<float> signal(480, 0.1f);
        squad::EchoCanceller filter;
        for (const double invalid : {-0.01, 1.01, std::nan(""), std::numeric_limits<double>::infinity()})
            QVERIFY_THROWS_EXCEPTION(std::invalid_argument, filter.setSuppression(invalid));
        for (int cycle = 0; cycle < 20; ++cycle) {
            filter.setSuppression(1.0).render(signal, rate, cycle * 10, 0);
            QCOMPARE(filter.capture(signal, rate, cycle * 10, 0).size(), signal.size());
            filter.setSuppression(0.0);
            QCOMPARE(filter.capture(signal, rate, cycle * 10, 0), signal);
            filter.setSuppression(std::nullopt);
            QCOMPARE(filter.capture(signal, rate, cycle * 10, 0), signal);
        }
    }

    void echoHandlesFragmentedNativeRates_data() {
        QTest::addColumn<int>("rate");
        QTest::addColumn<int>("renderRate");
        for (const auto rate : {8000, 16000, 44100, 48000, 96000, 192000})
            QTest::newRow(qPrintable(QString::number(rate))) << rate << rate;
        QTest::newRow("16k-input-48k-output") << 16000 << 48000;
        QTest::newRow("48k-input-44k-output") << 48000 << 44100;
        QTest::newRow("44k-input-48k-output") << 44100 << 48000;
    }

    void echoHandlesFragmentedNativeRates() {
        QFETCH(int, rate); QFETCH(int, renderRate);
        squad::EchoCanceller echo;
        const std::vector<float> reference(size_t(renderRate / 100), 0);
        const auto fragment = size_t(rate / 300);
        std::vector<float> input(size_t(rate / 100));
        double inputEnergy = 0, outputEnergy = 0;
        size_t outputSamples = 0;
        for (int frame = 0; frame < 100; ++frame) {
            for (size_t i = 0; i < input.size(); ++i)
                input[i] = float(0.15 * std::sin(2 * std::numbers::pi * 440 * (frame * input.size() + i) / rate));
            echo.render(reference, renderRate, frame * 10, 20);
            const auto first = echo.capture(std::span(input).first(fragment), rate, frame * 10, 10);
            const auto second = echo.capture(std::span(input).subspan(fragment), rate, frame * 10, 10);
            outputSamples += first.size() + second.size();
            for (auto sample : first) { QVERIFY(std::isfinite(sample)); outputEnergy += sample * sample; }
            for (auto sample : second) { QVERIFY(std::isfinite(sample)); outputEnergy += sample * sample; }
            for (auto sample : input) inputEnergy += sample * sample;
        }
        QCOMPARE(outputSamples, size_t(rate));
        QVERIFY(outputEnergy / inputEnergy > 0.8);
        QVERIFY(outputEnergy / inputEnergy < 1.2);
    }

    void echoReducesKnownPlaybackReflection() {
        constexpr int rate = 48000, delay = 1440, frames = 800;
        std::mt19937 random(42);
        std::uniform_real_distribution<float> noise(-0.2f, 0.2f);
        std::vector<float> reference(frames * 480);
        float previous = 0;
        for (auto& sample : reference) { previous = 0.7f * previous + 0.3f * noise(random); sample = previous; }
        squad::EchoCanceller echo;
        squad::AudioProcessor analysis(rate);
        double inputEnergy = 0, outputEnergy = 0;
        for (int frame = 0; frame < frames; ++frame) {
            const auto offset = frame * 480;
            echo.render(std::span(reference).subspan(offset, 480), rate, frame * 10, 30);
            std::array<float, 480> capture{};
            for (int i = 0; i < 480; ++i)
                if (offset + i >= delay) capture[i] = reference[size_t(offset + i - delay)] * 0.5f;
            for (auto sample : capture) analysis.observeInput(sample);
            const auto output = echo.capture(capture, rate, frame * 10, 0);
            for (auto sample : output) analysis.observeOutput(analysis.filter(sample));
            QCOMPARE(output.size(), capture.size());
            if (frame < 400) continue;
            for (auto value : capture) inputEnergy += value * value;
            for (auto value : output) { QVERIFY(std::isfinite(value)); outputEnergy += value * value; }
        }
        QVERIFY2(outputEnergy / inputEnergy < 0.04,
            qPrintable(QString::number(10 * std::log10(outputEnergy / inputEnergy))));
        QVERIFY(analysis.levels().inputDb - analysis.levels().outputDb > 10);
        const auto levels = analysis.levels();
        QVERIFY(*std::max_element(levels.inputSpectrum.begin(), levels.inputSpectrum.end())
            - *std::max_element(levels.outputSpectrum.begin(), levels.outputSpectrum.end()) > 10);
        for (auto gain : analysis.filterResponse()) QCOMPARE(gain, 0.0);
    }

    void echoPreservesFullbandWithoutPlayback() {
        constexpr int rate = 48000, frames = 200;
        constexpr std::array frequencies{173, 397, 911, 2039, 4093, 7013, 11003, 17011};
        std::array<double, frequencies.size()> sine{}, cosine{};
        const std::array<float, 480> silence{};
        squad::EchoCanceller echo;
        for (int frame = 0; frame < frames; ++frame) {
            std::array<float, 480> capture{};
            for (int i = 0; i < 480; ++i)
                for (const auto frequency : frequencies)
                    capture[i] += float(0.03 * std::sin(2 * std::numbers::pi * frequency * (frame * 480 + i) / rate));
            echo.render(silence, rate, frame * 10, 20);
            const auto output = echo.capture(capture, rate, frame * 10, 0);
            QCOMPARE(output.size(), capture.size());
            if (frame < 100) continue;
            for (int i = 0; i < 480; ++i) {
                QVERIFY(std::isfinite(output[i]));
                for (size_t band = 0; band < frequencies.size(); ++band) {
                    const double phase = 2 * std::numbers::pi * frequencies[band] * (frame * 480 + i) / rate;
                    sine[band] += output[i] * std::sin(phase);
                    cosine[band] += output[i] * std::cos(phase);
                }
            }
        }
        // Independent of filter delay. A fixed low-pass cannot satisfy this.
        for (size_t band = 0; band < frequencies.size(); ++band) {
            const double gain = 2 * std::hypot(sine[band], cosine[band]) / (rate * 0.03);
            QVERIFY2(gain > 0.85 && gain < 1.15, qPrintable(QString("%1 Hz: %2").arg(frequencies[band]).arg(gain)));
        }
    }

    void echoPreservesNearSignalWithClockDrift_data() {
        QTest::addColumn<int>("driftPpm");
        QTest::addColumn<double>("strength");
        QTest::newRow("slower-capture-clock") << -200 << -1.0;
        QTest::newRow("same-clock") << 0 << -1.0;
        QTest::newRow("faster-capture-clock") << 200 << -1.0;
        QTest::newRow("manual-low") << 0 << 0.05;
        QTest::newRow("manual-medium") << 0 << 0.5;
        QTest::newRow("manual-high") << 0 << 1.0;
    }
    void echoPreservesNearSignalWithClockDrift() {
        QFETCH(int, driftPpm); QFETCH(double, strength);
        constexpr int rate = 48000, frames = 1200, delay = 1440;
        constexpr double nearAmplitude = 0.05, frequency = 700;
        std::mt19937 random(42);
        std::uniform_real_distribution<float> noise(-0.2f, 0.2f);
        std::vector<float> reference(frames * 480 + 480);
        float previous = 0;
        for (auto& sample : reference) { previous = 0.7f * previous + 0.3f * noise(random); sample = previous; }
        squad::EchoCanceller echo;
        echo.setSuppression(strength < 0 ? std::nullopt : std::optional(strength));
        double nearSin = 0, nearCos = 0, nearEnergy = 0;
        double farInput = 0, farOutput = 0;
        int nearSamples = 0;
        for (int frame = 0; frame < frames; ++frame) {
            const int offset = frame * 480;
            echo.render(std::span(reference).subspan(offset, 480), rate, frame * 10, 30);
            std::array<float, 480> capture{};
            for (int i = 0; i < 480; ++i) {
                const double position = (offset + i) * (1 + driftPpm / 1000000.0) - delay;
                if (position >= 0) {
                    const auto index = size_t(position);
                    capture[i] = float(0.5 * std::lerp(reference[index], reference[index + 1], position - index));
                }
                if (frame >= 400 && frame < 800)
                    capture[i] += float(nearAmplitude * std::sin(2 * std::numbers::pi * frequency * (offset + i) / rate));
            }
            const auto output = echo.capture(capture, rate, frame * 10, 0);
            QCOMPARE(output.size(), capture.size());
            for (int i = 0; i < 480; ++i) {
                QVERIFY(std::isfinite(output[size_t(i)]));
                if (frame >= 600 && frame < 800) {
                    const double phase = 2 * std::numbers::pi * frequency * (offset + i) / rate;
                    nearSin += output[size_t(i)] * std::sin(phase);
                    nearCos += output[size_t(i)] * std::cos(phase);
                    nearEnergy += output[size_t(i)] * output[size_t(i)]; ++nearSamples;
                } else if (frame >= 1000) {
                    farInput += capture[size_t(i)] * capture[size_t(i)];
                    farOutput += output[size_t(i)] * output[size_t(i)];
                }
            }
        }
        // Quadrature projection tolerates AEC latency without hiding loss of
        // the wanted signal. Far-end-only recovery also rejects mere bypass.
        const double amplitude = 2 * std::hypot(nearSin, nearCos) / nearSamples;
        const double gain = amplitude / nearAmplitude;
        const double nearFraction = amplitude * amplitude * nearSamples / (2 * nearEnergy);
        const double echoRatio = farOutput / farInput;
        qInfo() << "clock drift ppm" << driftPpm << "near gain" << gain
                << "wanted energy fraction" << nearFraction << "remaining echo energy" << echoRatio;
        QVERIFY(gain > 0.75 && gain < 1.25);
        QVERIFY(nearFraction > 0.8);
        QVERIFY(echoRatio < 0.1);
    }

    void rawAnalysisSurvivesBufferedUpstreamFiltering() {
        squad::AudioProcessor raw(48000), buffered(48000, {-6, 0, 0});
        for (int i = 0; i < 6000; ++i) {
            const auto sample = i == 5999 ? 1.0f : float(0.2 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
            (void)raw.process(sample);
            buffered.observeInput(sample);
        }
        // Upstream frame buffering changes output size and timing. It must not
        // change the raw spectrum or conceal the full-scale device sample.
        for (int i = 0; i < 4800; ++i)
            buffered.observeOutput(buffered.filter(float(0.04 * std::sin(2 * std::numbers::pi * 730 * i / 48000))));
        const auto levels = buffered.levels(), original = raw.levels();
        QCOMPARE(levels.inputDb, original.inputDb);
        QCOMPARE(levels.inputSpectrum, original.inputSpectrum);
        QCOMPARE(levels.fundamentalHz, original.fundamentalHz);
        QVERIFY(levels.clipped);
        QVERIFY(levels.spectrumReady);
        QVERIFY(levels.outputDb < -35 && levels.outputDb > -38);
        QVERIFY(levels.outputSpectrum != levels.inputSpectrum);
        squad::AudioProcessor outputOnly(48000);
        outputOnly.observeOutput(outputOnly.filter(0.1f));
        QCOMPARE(outputOnly.levels().inputDb, -96.0);
        QVERIFY(std::abs(outputOnly.levels().outputDb + 20) < 0.001);
        QVERIFY(!outputOnly.levels().spectrumReady);
    }

    void echoRejectsInvalidInput() {
        squad::EchoCanceller echo;
        const std::vector<float> samples(480, 0.1f);
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.capture(samples, 0, 0, 0));
        echo.render(samples, 48000, 0, 0);
        QCOMPARE(echo.capture(samples, 48001, 0, 0), samples);
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.render(samples, 48000, -1, 0));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.render(samples, 48000, 0, 501));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.capture(std::vector<float>(48001), 48000, 0, 0));
        const std::array<float, 1> invalid{std::numeric_limits<float>::quiet_NaN()};
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, echo.capture(invalid, 48000, 0, 0));
        QCOMPARE(echo.capture(samples, 48000, 0, 0), samples);
    }

    void echoChunkBoundariesDoNotChangeTheSignal() {
        squad::EchoCanceller complete, fragmented;
        std::array<float, 960> reference{}, microphone{};
        for (int block = 0; block < 100; ++block) {
            for (size_t i = 0; i < reference.size(); ++i) {
                const double phase = (block * 960 + i) / 48000.0;
                reference[i] = float(0.1 * std::sin(2 * std::numbers::pi * 730 * phase));
                microphone[i] = float(reference[i] * 0.4 + 0.15 * std::sin(2 * std::numbers::pi * 440 * phase));
            }
            complete.render(reference, 48000, block * 20, 20);
            fragmented.render(std::span(reference).first(201), 48000, block * 20, 20);
            fragmented.render(std::span(reference).subspan(201), 48000, block * 20, 20);
            const auto expected = complete.capture(microphone, 48000, block * 20, 10);
            std::vector<float> actual;
            int used = 0;
            for (const auto count : {101, 379, 17, 463}) {
                const auto part = fragmented.capture(std::span(microphone).subspan(used, count), 48000, block * 20, 10);
                actual.insert(actual.end(), part.begin(), part.end());
                used += count;
            }
            QCOMPARE(actual, expected);
        }
        // Neither a device reset nor turning processing off retains a fragment
        // from the preceding microphone in the next output block.
        QVERIFY(fragmented.capture(std::span(microphone).first(17), 48000, 2000, 0).empty());
        fragmented.reset();
        QCOMPARE(fragmented.capture(microphone, 44100, 2000, 0), std::vector<float>(microphone.begin(), microphone.end()));
    }

    void bypassPreservesSamples() {
        squad::AudioProcessor audio(48000);
        for (int i = 0; i < 5000; ++i) {
            const auto sample = float(0.3 * std::sin(i * 0.1));
            QCOMPARE(audio.process(sample), sample);
        }
    }

    void gainAndClippingAreMeasured() {
        squad::AudioProcessor audio(48000, {6, 0, 0});
        for (int i = 0; i < 5000; ++i) (void)audio.process(0.25f);
        const auto levels = audio.levels();
        QVERIFY(std::abs((levels.outputDb - levels.inputDb) - 6) < 0.01);
        QVERIFY(!levels.clipped);
        for (int i = 0; i < 3000; ++i) QCOMPARE(audio.process(0.8f), 1.0f);
        QVERIFY(audio.levels().clipped);
    }

    void automaticInputProtectionPreservesCleanSpeechAndReducesRumble() {
        for (const auto rate : {8000, 44100, 48000, 96000}) {
            squad::AudioProcessor audio(rate, {0, 0, 0, true, true});
            double inputRumble = 0, outputRumble = 0, inputVoice = 0, outputVoice = 0;
            for (int i = 0; i < rate * 3; ++i) {
                const auto angle = 2 * std::numbers::pi * i / rate;
                const auto input = float(0.7 * std::sin(angle * 25) + 0.05 * std::sin(angle * 440));
                const auto output = audio.process(input);
                QVERIFY(std::isfinite(output)); QVERIFY(std::abs(output) <= 0.890001);
                if (i >= rate * 2) {
                    inputRumble += input * std::sin(angle * 25); outputRumble += output * std::sin(angle * 25);
                    inputVoice += input * std::sin(angle * 440); outputVoice += output * std::sin(angle * 440);
                }
            }
            QVERIFY(audio.highPassHz() >= 90); QVERIFY(audio.highPassHz() <= 100);
            QVERIFY(std::abs(outputRumble / inputRumble) < 0.1);
            QVERIFY(std::abs(outputVoice / inputVoice) > 0.9);
            for (int i = 0; i < rate * 4; ++i) (void)audio.process(float(0.2 * std::sin(2 * std::numbers::pi * 440 * i / rate)));
            QVERIFY(audio.highPassHz() <= 20.01);
            QVERIFY(std::abs(audio.gainDb()) < 0.01);
            const auto response = audio.filterResponse();
            QVERIFY(std::isfinite(response.front()));
        }
    }
    void automaticGainLeavesHeadroomWithoutHidingDamagedInput() {
        squad::AudioProcessor audio(48000, {0, 0, 0, true, false});
        for (int i = 0; i < 48000; ++i) {
            const float input = std::clamp(float(2 * std::sin(i * 0.1)), -1.0f, 1.0f);
            QVERIFY(std::abs(audio.process(input)) <= 0.890001f);
        }
        QVERIFY(audio.levels().clipped); // Raw capture still needs a user warning.
        QVERIFY(audio.gainDb() < -0.9);
        for (int i = 0; i < 240000; ++i) (void)audio.process(0.1f);
        QVERIFY(std::abs(audio.gainDb()) < 0.01);
        QVERIFY(!audio.levels().clipped);
        audio.configure({6, 0, 0, false, false});
        QVERIFY(std::abs(audio.process(0.1f) - 0.199526f) < 0.00001f);
        QCOMPARE(audio.highPassHz(), 0);
    }
    void automaticLowCutRespectsManualHighCutAndRejectsInvalidOverride() {
        squad::AudioProcessor audio(8000, {0, 300, 100, true, true});
        for (int i = 0; i < 24000; ++i) (void)audio.process(float(0.4 * std::sin(i * 0.02)));
        QVERIFY(audio.highPassHz() <= 50);
        const auto cut = audio.highPassHz();
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, audio.configure({0, 300, 100, false, false}));
        QCOMPARE(audio.highPassHz(), cut);
        for (const auto sample : {std::numeric_limits<float>::infinity(), std::numeric_limits<float>::quiet_NaN(), -std::numeric_limits<float>::infinity()})
            QVERIFY(std::isfinite(audio.process(sample)));
    }
    void reducingGainDoesNotHideClippedInput() {
        squad::AudioProcessor audio(48000, {-12, 0, 0});
        for (int i = 0; i < 4096; ++i) (void)audio.process(i % 2 ? 1.0f : -1.0f);
        QVERIFY(audio.levels().outputDb < -11);
        QVERIFY(audio.levels().clipped);
        for (int i = 0; i < 4096; ++i) (void)audio.process(0.25f);
        QVERIFY(!audio.levels().clipped);
    }

    void filterResponseMatchesConfiguredTransfer() {
        const auto neutral = squad::AudioProcessor(48000).filterResponse();
        for (const auto value : neutral) QVERIFY(std::abs(value) < 1e-9);
        const auto gain = squad::AudioProcessor(48000, {6, 0, 0}).filterResponse();
        for (const auto value : gain) QVERIFY(std::abs(value - 6.0) < 1e-9);

        squad::AudioProcessor filtered(48000, {0, 300, 6000});
        const auto response = filtered.filterResponse();
        auto nearest = [](const auto& values, double frequency) {
            const auto index = std::size_t(std::round(std::log(frequency / 20.0)
                / std::log(20000.0 / 20.0) * (values.size() - 1)));
            return values[std::min(index, values.size() - 1)];
        };
        QVERIFY(nearest(response, 50) < -20);
        QVERIFY(nearest(response, 1000) > -1);
        QVERIFY(nearest(response, 10000) < -10);
    }

    void filterResponseAgreesWithSteadyToneMeasurements_data() {
        QTest::addColumn<double>("sampleRate");
        QTest::addColumn<double>("gainDb");
        QTest::addColumn<double>("highPassHz");
        QTest::addColumn<double>("lowPassHz");
        QTest::addColumn<int>("bin");
        QTest::newRow("44100 highpass attenuation") << 44100.0 << 3.0 << 120.0 << 7000.0 << 12;
        QTest::newRow("44100 lowpass passband") << 44100.0 << -4.0 << 0.0 << 9000.0 << 150;
        QTest::newRow("48000 combined passband") << 48000.0 << 6.0 << 300.0 << 6000.0 << 128;
        QTest::newRow("48000 highpass cutoff") << 48000.0 << 0.0 << 300.0 << 6000.0 << 100;
        QTest::newRow("96000 combined passband") << 96000.0 << -3.0 << 1000.0 << 18000.0 << 190;
        QTest::newRow("96000 lowpass attenuation") << 96000.0 << -3.0 << 1000.0 << 6000.0 << 225;
    }

    void filterResponseAgreesWithSteadyToneMeasurements() {
        QFETCH(double, sampleRate);
        QFETCH(double, gainDb);
        QFETCH(double, highPassHz);
        QFETCH(double, lowPassHz);
        QFETCH(int, bin);
        const auto maximum = std::min(20000.0, sampleRate * 0.45);
        const auto frequency = 20.0 * std::pow(maximum / 20.0, double(bin) / 255.0);
        squad::AudioProcessor audio(sampleRate, {gainDb, highPassHz, lowPassHz});
        constexpr int seconds = 2;
        const auto samples = int(sampleRate * seconds);
        double inputPower = 0;
        double outputPower = 0;
        for (int i = 0; i < samples; ++i) {
            const auto sample = 0.1 * std::sin(2 * std::numbers::pi * frequency * i / sampleRate);
            const auto output = audio.process(float(sample));
            if (i >= samples / 2) { inputPower += sample * sample; outputPower += output * output; }
        }
        const auto measured = 10 * std::log10(outputPower / inputPower);
        const auto response = audio.filterResponse();
        QVERIFY(std::isfinite(measured));
        QVERIFY(std::abs(measured - response[std::size_t(bin)]) < 0.35);

        const auto beforeRejected = response;
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, audio.configure({0, 18000, 1000}));
        const auto afterRejected = audio.filterResponse();
        for (std::size_t i = 0; i < beforeRejected.size(); ++i)
            QVERIFY(std::abs(beforeRejected[i] - afterRejected[i]) < 1e-12);

        const squad::InputProfile replacement{-2, 200, std::min(12000.0, maximum - 1)};
        audio.configure(replacement);
        const auto expected = squad::AudioProcessor(sampleRate, replacement).filterResponse();
        const auto afterConfigure = audio.filterResponse();
        for (std::size_t i = 0; i < expected.size(); ++i)
            QVERIFY(std::abs(expected[i] - afterConfigure[i]) < 1e-12);
    }

    void filterResponseRemainsFiniteAtExtremeCutoffs() {
        const auto response = squad::AudioProcessor(48000, {24, 19900, 19999}).filterResponse();
        for (const auto value : response) QVERIFY(std::isfinite(value));
    }

    void filtersAttenuateTheConfiguredBands_data() {
        QTest::addColumn<double>("high");
        QTest::addColumn<double>("low");
        QTest::addColumn<double>("frequency");
        QTest::addColumn<bool>("attenuated");
        QTest::newRow("highpass rejects bass") << 300.0 << 0.0 << 50.0 << true;
        QTest::newRow("highpass retains speech band") << 100.0 << 0.0 << 1000.0 << false;
        QTest::newRow("lowpass rejects treble") << 0.0 << 1500.0 << 10000.0 << true;
        QTest::newRow("lowpass retains speech band") << 0.0 << 6000.0 << 1000.0 << false;
        QTest::newRow("combined passband") << 100.0 << 6000.0 << 1000.0 << false;
    }

    void filtersAttenuateTheConfiguredBands() {
        QFETCH(double, high); QFETCH(double, low); QFETCH(double, frequency); QFETCH(bool, attenuated);
        squad::AudioProcessor audio(48000, {0, high, low});
        for (int i = 0; i < 48000; ++i)
            (void)audio.process(float(0.25 * std::sin(2 * std::numbers::pi * frequency * i / 48000)));
        const auto levels = audio.levels();
        if (attenuated) QVERIFY(levels.outputDb < levels.inputDb - 25);
        else QVERIFY(std::abs(levels.outputDb - levels.inputDb) < 0.5);
    }

    void spectrumLocatesToneAndSilence() {
        squad::AudioProcessor audio(48000);
        QCOMPARE(audio.levels().strongestHz, 0.0);
        QCOMPARE(audio.levels().inputDb, -96.0);
        const auto bandFrequency = 440.0;
        for (int i = 0; i < 8192; ++i)
            (void)audio.process(float(0.25 * std::sin(2 * std::numbers::pi * bandFrequency * i / 48000)));
        QVERIFY(std::abs(audio.levels().strongestHz - bandFrequency) < 2);
        const auto bins = audio.levels().inputSpectrum;
        QVERIFY(std::abs(*std::max_element(bins.begin(), bins.end()) - 20 * std::log10(0.25)) < 1.5);
        for (int i = 0; i < 8192; ++i) (void)audio.process(0);
        QCOMPARE(audio.levels().strongestHz, 0.0);
    }

    void stereoSpectraPreserveOppositePhaseAndIndependentTones() {
        squad::AudioProcessor same(48000), opposite(48000), independent(48000);
        for (int i = 0; i < 12000; ++i) {
            const auto left = float(0.2 * std::sin(2 * std::numbers::pi * 440 * i / 48000));
            const auto right = float(0.2 * std::sin(2 * std::numbers::pi * 3000 * i / 48000));
            same.observeInput({left, left}).observeOutput({left, left});
            opposite.observeInput({left, -left}).observeOutput({left, -left});
            independent.observeInput({left, right}).observeOutput({left, right});
        }
        QCOMPARE(same.levels().inputSpectrum, opposite.levels().inputSpectrum);
        QCOMPARE(same.levels().outputSpectrum, opposite.levels().outputSpectrum);
        const auto levels = independent.levels();
        const auto bin = [](double hz) { return size_t(std::round(std::log(hz / 20) / std::log(1000) * 255)); };
        QVERIFY(levels.inputSpectrum[bin(440)] > -24);
        QVERIFY(levels.inputSpectrum[bin(3000)] > -24);
        QVERIFY(levels.inputSpectrum[bin(1500)] < -70);
        QCOMPARE(levels.inputSpectrum, levels.outputSpectrum);
    }

    void spectrumFindsTonesBetweenFormerMeasurementPoints_data() {
        QTest::addColumn<double>("frequency");
        for (double frequency : {110.0, 220.0, 1000.0, 5000.0, 14000.0})
            QTest::newRow(qPrintable(QString::number(frequency))) << frequency;
    }

    void spectrumFindsTonesBetweenFormerMeasurementPoints() {
        QFETCH(double, frequency);
        squad::AudioProcessor audio(48000);
        for (int i = 0; i < 12000; ++i)
            (void)audio.process(float(0.25 * std::sin(2 * std::numbers::pi * frequency * i / 48000)));
        const auto result = audio.levels();
        QVERIFY2(std::abs(result.strongestHz - frequency) < 2, qPrintable(QString::number(result.strongestHz)));
        QVERIFY(*std::max_element(result.inputSpectrum.begin(), result.inputSpectrum.end()) > -14);
    }

    void fundamentalFollowsPeriodicityRatherThanLoudestHarmonic_data() {
        QTest::addColumn<double>("sampleRate");
        QTest::addColumn<double>("frequency");
        QTest::addColumn<bool>("missingFundamental");
        for (double rate : {8000.0, 44100.0, 48000.0, 96000.0, 192000.0}) {
            for (double frequency : {60.0, 110.0, 220.0, 440.0, 880.0}) {
                QTest::newRow(qPrintable(QString("%1 Hz at %2").arg(frequency).arg(rate))) << rate << frequency << false;
            }
            QTest::newRow(qPrintable(QString("missing fundamental at %1").arg(rate))) << rate << 220.0 << true;
        }
    }

    void fundamentalFollowsPeriodicityRatherThanLoudestHarmonic() {
        QFETCH(double, sampleRate); QFETCH(double, frequency); QFETCH(bool, missingFundamental);
        squad::AudioProcessor audio(sampleRate);
        for (int i = 0; i < sampleRate; ++i) {
            const auto phase = 2 * std::numbers::pi * frequency * i / sampleRate;
            const auto sample = missingFundamental ? 0.2 * std::sin(2 * phase) + 0.1 * std::sin(3 * phase)
                : 0.1 * std::sin(phase) + 0.25 * std::sin(2 * phase) + 0.08 * std::sin(3 * phase);
            (void)audio.process(float(sample));
        }
        const auto result = audio.levels();
        QVERIFY2(std::abs(result.fundamentalHz - frequency) / frequency < 0.01,
                 qPrintable(QString::number(result.fundamentalHz)));
        QVERIFY(std::abs(result.strongestHz - 2 * frequency) < sampleRate / 4096);
    }

    void silenceNoiseAndDcDoNotProduceAFundamental() {
        squad::AudioProcessor audio(48000);
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
        std::minstd_rand random(17);
        for (int i = 0; i < 24000; ++i)
            (void)audio.process(float(0.2 * (double(random()) / random.max() - 0.5)));
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
        for (int i = 0; i < 12000; ++i) (void)audio.process(0.25f);
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
        QCOMPARE(audio.levels().strongestHz, 0.0);
        for (int i = 0; i < 12000; ++i) (void)audio.process(0);
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
    }

    void analysisDoesNotChangeAudioOrFollowTheUsersFilters() {
        squad::AudioProcessor audio(48000, {0, 1000, 0});
        for (int i = 0; i < 12000; ++i)
            (void)audio.process(float(0.25 * std::sin(2 * std::numbers::pi * 220 * i / 48000)));
        const auto result = audio.levels();
        QVERIFY(std::abs(result.fundamentalHz - 220) < 2);
        QVERIFY(result.outputDb < result.inputDb - 20);
        QVERIFY(result.spectrumReady);
        const auto filtered = *std::max_element(result.outputSpectrum.begin(), result.outputSpectrum.end());
        const auto raw = *std::max_element(result.inputSpectrum.begin(), result.inputSpectrum.end());
        QVERIFY(filtered < raw - 20);
    }

    void analysisWindowCost() {
        squad::AudioProcessor audio(48000);
        for (int i = 0; i < 12000; ++i)
            (void)audio.process(float(0.2 * std::sin(2 * std::numbers::pi * 220 * i / 48000)));
        QBENCHMARK {
            const auto result = audio.levels();
            QVERIFY(result.fundamentalHz > 219 && result.fundamentalHz < 221);
        }
    }

    void outOfRangeTonesDoNotBecomeFalseSubharmonics_data() {
        QTest::addColumn<double>("frequency");
        for (double frequency : {25.0, 1500.0, 2000.0, 3000.0, 8000.0, 14000.0})
            QTest::newRow(qPrintable(QString::number(frequency))) << frequency;
    }

    void outOfRangeTonesDoNotBecomeFalseSubharmonics() {
        QFETCH(double, frequency);
        squad::AudioProcessor audio(48000);
        for (int i = 0; i < 24000; ++i)
            (void)audio.process(float(0.25 * std::sin(2 * std::numbers::pi * frequency * i / 48000)));
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
    }

    void quietModulatedToneRemainsMeasurableAndThenClears() {
        squad::AudioProcessor audio(44100);
        for (int i = 0; i < 22050; ++i) {
            const auto time = double(i) / 44100;
            const auto envelope = 0.001 * (1 + 0.1 * std::sin(2 * std::numbers::pi * 3 * time));
            (void)audio.process(float(envelope * std::sin(2 * std::numbers::pi * 220 * time)));
        }
        QVERIFY(std::abs(audio.levels().fundamentalHz - 220) < 2);
        for (int i = 0; i < 12000; ++i) (void)audio.process(0);
        QCOMPARE(audio.levels().fundamentalHz, 0.0);
        QCOMPARE(audio.levels().strongestHz, 0.0);
    }

    void invalidValuesCannotPoisonProcessing() {
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, squad::AudioProcessor(0));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, squad::AudioProcessor(48000, {100, 0, 0}));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, squad::AudioProcessor(8000, {0, 0, 6000}));
        squad::AudioProcessor audio(48000);
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, audio.configure({0, 500, 100}));
        QCOMPARE(audio.process(std::numeric_limits<float>::quiet_NaN()), 0.0f);
        QCOMPARE(audio.process(std::numeric_limits<float>::infinity()), 0.0f);
        QCOMPARE(audio.process(0.5f), 0.5f);
    }

    void profilesRemainIndependentAndSurviveRestart() {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto filename = directory.filePath("audio.ini");
        {
            squad::AudioProfiles profiles(filename);
            profiles.saveInput("microphone-a", {3, 80, 8000});
            profiles.saveInput("airpods", {-2, 150, 6000});
            profiles.saveOutput("airpods", 0.3);
            profiles.saveOutput("speakers", 0.8);
            profiles.saveNotificationVolume("airpods", 0.2).saveReadBotMessages("airpods", true);
            profiles.saveNotificationVolume("speakers", 0);
            profiles.saveBotVoice("airpods", "com.apple.voice.english").saveBotVoice("speakers", "");
            profiles.select(true, {}).select(false, "airpods");
        }
        squad::AudioProfiles restored(filename);
        QVERIFY((restored.input("microphone-a") == squad::InputProfile{3, 80, 8000}));
        QVERIFY((restored.input("airpods") == squad::InputProfile{-2, 150, 6000}));
        QCOMPARE(restored.output("airpods"), 0.3);
        QCOMPARE(restored.output("speakers"), 0.8);
        QVERIFY((restored.input("unknown") == squad::InputProfile{0, 0, 0, true, true}));
        QCOMPARE(restored.output("unknown"), 0.5);
        QCOMPARE(restored.notificationVolume("unknown"), 0.5);
        QVERIFY(!restored.readBotMessages("unknown"));
        QCOMPARE(restored.notificationVolume("airpods"), 0.2);
        QVERIFY(restored.readBotMessages("airpods"));
        QCOMPARE(restored.notificationVolume("speakers"), 0.0);
        QVERIFY(!restored.readBotMessages("speakers"));
        QCOMPARE(restored.botVoice("unknown"), QString{});
        QCOMPARE(restored.botVoice("airpods"), "com.apple.voice.english");
        QCOMPARE(restored.botVoice("speakers"), QString{});
        restored.saveBotVoice("airpods", "");
        QCOMPARE(squad::AudioProfiles(filename).botVoice("airpods"), QString{});
        QCOMPARE(restored.selection(true), QByteArray{});
        QCOMPARE(restored.selection(false), QByteArray("airpods"));
        restored.saveOutput("airpods", 0.1);
        QVERIFY((restored.input("airpods") == squad::InputProfile{-2, 150, 6000}));
    }

    void invalidProfilesAndUnwritableStorageAreReported() {
        QTemporaryDir directory;
        squad::AudioProfiles profiles(directory.filePath("profiles.ini"));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveInput({}, {}));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveInput("a", {0, 200, 100}));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveOutput("a", 2));
        for (double value : {-0.1, 1.1, std::numeric_limits<double>::quiet_NaN(), std::numeric_limits<double>::infinity()})
            QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveNotificationVolume("a", value));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveReadBotMessages({}, true));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveBotVoice({}, "voice"));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveNoiseSuppression("a", -0.1));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveNoiseSuppression("a", 1.1));
        QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveNoiseSuppression("a", std::numeric_limits<double>::infinity()));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, ([&] {
            squad::AudioProfiles unwritable(directory.path());
            unwritable.saveOutput("a", 0.5);
        })());
    }

    void corruptedNotificationSettingsAreRejected() {
        QTemporaryDir directory;
        const auto path = directory.filePath("audio.ini");
        QSettings settings(path, QSettings::IniFormat);
        settings.setValue("output/independentVolumes", true);
        for (const auto& value : {QVariant("invalid"), QVariant(-1), QVariant(2)}) {
            settings.setValue("output/61/notificationVolume", value); settings.sync();
            QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).notificationVolume("a"));
        }
        settings.setValue("output/61/readBotMessages", "sometimes"); settings.sync();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).readBotMessages("a"));
        settings.setValue("output/independentVolumes", "sometimes"); settings.sync();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles{path});
    }

    void inputAutomationPersistsPerDeviceAndPreservesLegacyManualSettings() {
        QTemporaryDir directory;
        const auto path = directory.filePath("audio.ini");
        {
            QSettings legacy(path, QSettings::IniFormat);
            legacy.setValue("input/61/gainDb", 3);
            legacy.setValue("input/61/highPassHz", 80);
        }
        squad::AudioProfiles profiles(path);
        QVERIFY((profiles.input("a") == squad::InputProfile{3, 80, 0, false, false}));
        QVERIFY((profiles.input("b") == squad::InputProfile{0, 0, 0, true, true}));
        profiles.saveInput("a", {0, 20, 0, true, false});
        profiles.saveInput("b", {-2, 0, 0, false, true});
        squad::AudioProfiles restored(path);
        QVERIFY((restored.input("a") == squad::InputProfile{0, 20, 0, true, false}));
        QVERIFY((restored.input("b") == squad::InputProfile{-2, 0, 0, false, true}));
        QSettings malformed(path, QSettings::IniFormat);
        malformed.setValue("input/61/gainAutomatic", "sometimes"); malformed.sync();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).input("a"));
    }

    void voiceActivationDefaultsOnAndPreservesExplicitDeviceChoices() {
        QTemporaryDir dir;
        const auto path = dir.filePath("audio.ini");
        {
            squad::AudioProfiles profiles(path);
            const auto initial = profiles.voiceActivation("microphone");
            QVERIFY(initial.enabled);
            QVERIFY(initial.automatic);
            QVERIFY(!initial.minimumEnabled); QCOMPARE(initial.minimumDb, -45);
            profiles.saveVoiceActivation("microphone", {true, false, -38});
            profiles.saveVoiceActivation("headset", {true, true, -48, true, -35});
            profiles.saveVoiceActivation("disabled", {false, false, -40});
            QVERIFY_THROWS_EXCEPTION(std::invalid_argument, profiles.saveVoiceActivation("headset", {true, true, -90}));
        }
        const squad::AudioProfiles restored(path);
        const auto manual = restored.voiceActivation("microphone");
        QVERIFY(manual.enabled); QVERIFY(!manual.automatic); QCOMPARE(manual.thresholdDb, -38);
        const auto automatic = restored.voiceActivation("headset");
        QVERIFY(automatic.enabled); QVERIFY(automatic.automatic); QCOMPARE(automatic.thresholdDb, -48);
        QVERIFY(automatic.minimumEnabled); QCOMPARE(automatic.minimumDb, -35);
        QVERIFY(!manual.minimumEnabled);
        QVERIFY(!restored.voiceActivation("new-device").minimumEnabled);
        QVERIFY(restored.voiceActivation("new-device").enabled);
        QVERIFY(!restored.voiceActivation("disabled").enabled);
        for (const auto& [key, value] : QList<QPair<QString, QVariant>>{{"minimumDb", "invalid"}, {"minimumDb", -81}, {"minimumEnabled", "maybe"}}) {
            QSettings malformed(path, QSettings::IniFormat);
            malformed.setValue("input/68656164736574/activation/" + key, value); malformed.sync();
            QVERIFY_THROWS_EXCEPTION(std::runtime_error, squad::AudioProfiles(path).voiceActivation("headset"));
            malformed.remove("input/68656164736574/activation/" + key); malformed.sync();
        }
    }
    void noiseSuppressionIsOptionalPersistentAndDeviceBound() {
        QTemporaryDir directory;
        const auto filename = directory.filePath("profiles.ini");
        {
            squad::AudioProfiles profiles(filename);
            QCOMPARE(profiles.noiseSuppression("microphone"), 0.5);
            profiles.saveNoiseSuppression("microphone", 0.65).saveNoiseSuppression("headset", 0.3);
            profiles.saveInput("microphone", {6, 80, 9000}).saveOutput("microphone", 0.2);
            profiles.select(true, "headset");
        }
        squad::AudioProfiles restored(filename);
        QCOMPARE(restored.noiseSuppression("microphone"), 0.65);
        QCOMPARE(restored.noiseSuppression("headset"), 0.3);
        QCOMPARE(restored.noiseSuppression("new-device"), 0.5);
        QCOMPARE(restored.output("microphone"), 0.2);
        restored.saveNoiseSuppression("headset", 0);
        QCOMPARE(restored.noiseSuppression("headset"), 0.0);
        QCOMPARE(restored.noiseSuppression("microphone"), 0.65);
        squad::AudioProfiles reopened(filename);
        QCOMPARE(reopened.noiseSuppression("headset"), 0.0);
        QCOMPARE(reopened.noiseSuppression("microphone"), 0.65);
    }

    void malformedStoredValuesAreNotSilentlyUsed() {
        QTemporaryDir directory;
        const auto file = directory.filePath("profiles.ini");
        {
            QSettings settings(file, QSettings::IniFormat);
            settings.setValue("input/61/gainDb", "not-a-number");
            settings.setValue("output/independentVolumes", true);
            settings.setValue("output/61/volume", -1);
            settings.setValue("input/61/noiseSuppression", "not-a-number");
            settings.setValue("input/61/activation/automatic", "maybe");
            settings.setValue("input/62/activation/enabled", "yes");
            settings.setValue("input/63/activation/thresholdDb", "not-a-number");
            settings.sync();
        }
        squad::AudioProfiles profiles(file);
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)profiles.input("a"));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)profiles.output("a"));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)profiles.noiseSuppression("a"));
        for (const auto& device : {"a", "b", "c"})
            QVERIFY_THROWS_EXCEPTION(std::runtime_error, (void)profiles.voiceActivation(device));
    }

    void failedSaveDoesNotChangeTheActiveProfile() {
        QTemporaryDir directory;
        const auto blocked = directory.filePath("blocked");
        squad::AudioProfiles profiles(blocked + "/audio.ini");
        QFile obstacle(blocked);
        QVERIFY(obstacle.open(QIODevice::WriteOnly));
        obstacle.close();
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.saveVoiceActivation("a", {true, false, -20}));
        const auto activation = profiles.voiceActivation("a");
        QVERIFY(activation.enabled); QVERIFY(activation.automatic); QCOMPARE(activation.thresholdDb, -45);
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.saveInput("a", {6, 80, 6000}));
        QVERIFY((profiles.input("a") == squad::InputProfile{0, 0, 0, true, true}));
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.saveOutput("a", 0.9));
        QCOMPARE(profiles.output("a"), 0.5);
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.saveBotVoice("a", "voice"));
        QCOMPARE(profiles.botVoice("a"), QString{});
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.saveNoiseSuppression("a", 0));
        QCOMPARE(profiles.noiseSuppression("a"), 0.5);
        QVERIFY_THROWS_EXCEPTION(std::runtime_error, profiles.select(true, "a"));
        QCOMPARE(profiles.selection(true), QByteArray{});
    }
};

QTEST_MAIN(AudioTests)
#include "audio_tests.moc"
