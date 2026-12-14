#include "native_notifications.hpp"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QSettings>
#include <QStandardPaths>
#include <QUuid>
#include <QtTest>
#include <shobjidl.h>
#include <propkey.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.UI.Notifications.h>

class WindowsNotificationTests final : public QObject {
    Q_OBJECT
    QString shortcut;
    QSettings identities{QStringLiteral("HKEY_CURRENT_USER\\Software\\Classes\\AppUserModelId"), QSettings::NativeFormat};
    QString testId;
    QString displayNameKey;
private slots:
    void init() {
        const auto suffix = QUuid::createUuid().toString(QUuid::Id128);
        QCoreApplication::setApplicationName("SquadSpeak notification test " + suffix);
        testId = "app.squadspeak.test." + suffix;
        QGuiApplication::setDesktopFileName(testId);
        displayNameKey = testId + "/DisplayName";
        shortcut = QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation)
            + "/" + QCoreApplication::applicationName() + ".lnk";
        QVERIFY(!QFile::exists(shortcut));
        QVERIFY(!identities.contains(displayNameKey));
    }
    void passiveQueryDoesNotRegisterAndUnrelatedShortcutIsPreserved() {
        auto platform = NativeNotifications::platform();
        using P = DesktopNotifications::Permission;
        P permission = P::Unknown;
        platform.query(false, [&](auto access) { permission = access.permission; });
        QCOMPARE(permission, P::NotDetermined); QVERIFY(!QFile::exists(shortcut));
        QVERIFY(!identities.contains(displayNameKey));
        QFile foreign(shortcut); QVERIFY(foreign.open(QIODevice::WriteOnly | QIODevice::NewOnly));
        QCOMPARE(foreign.write("Keep me"), 7); foreign.close();
        platform.query(true, [&](auto access) { permission = access.permission; });
        QCOMPARE(permission, P::Unknown);
        QVERIFY(!identities.contains(displayNameKey));
        QVERIFY(foreign.open(QIODevice::ReadOnly)); QCOMPARE(foreign.readAll(), QByteArray("Keep me")); foreign.close();
    }
    void explicitEnableRegistersNativeIdentityAndChecksSystemPermission() {
        auto platform = NativeNotifications::platform();
        using P = DesktopNotifications::Permission;
        DesktopNotifications::Access result{P::Unknown, {}};
        const auto receive = [&](auto access) { result = access; };
        platform.query(true, receive);
        QCOMPARE(identities.value(displayNameKey).toString(), QCoreApplication::applicationName());
        QVERIFY(QFile::exists(shortcut));
        const auto id = QGuiApplication::desktopFileName().toStdWString();
        auto link = winrt::create_instance<IShellLinkW>(CLSID_ShellLink, CLSCTX_INPROC_SERVER);
        QVERIFY(SUCCEEDED(link.as<IPersistFile>()->Load(QDir::toNativeSeparators(shortcut).toStdWString().c_str(), STGM_READ)));
        wchar_t target[MAX_PATH]{};
        QVERIFY(SUCCEEDED(link->GetPath(target, MAX_PATH, nullptr, SLGP_RAWPATH)));
        QCOMPARE(QFileInfo(QString::fromWCharArray(target)), QFileInfo(QCoreApplication::applicationFilePath()));
        PROPVARIANT value{};
        QVERIFY(SUCCEEDED(link.as<IPropertyStore>()->GetValue(PKEY_AppUserModel_ID, &value)));
        QCOMPARE(value.vt, VARTYPE(VT_LPWSTR));
        const QString registered = QString::fromWCharArray(value.pwszVal); PropVariantClear(&value);
        QCOMPARE(registered, QGuiApplication::desktopFileName());
        // Check the OS independently. A missing notifier on a regular desktop is a failure.
        try {
            const auto notifier = winrt::Windows::UI::Notifications::ToastNotificationManager::CreateToastNotifier(id);
            const bool enabled = notifier.Setting() == winrt::Windows::UI::Notifications::NotificationSetting::Enabled;
            QCOMPARE(result.permission, enabled ? P::Authorized : P::Denied);
            QVERIFY(result.error.isEmpty());
        } catch (const winrt::hresult_error& error) {
            QCOMPARE(error.code().value, HRESULT_FROM_WIN32(ERROR_NOT_FOUND));
            TOKEN_ELEVATION elevation{};
            DWORD length = 0;
            QVERIFY(GetTokenInformation(GetCurrentProcessToken(), TokenElevation, &elevation, sizeof(elevation), &length));
            QVERIFY2(elevation.TokenIsElevated, "WinRT must resolve the registered toast identity on a standard desktop");
            QCOMPARE(result.permission, P::Unavailable);
            QVERIFY(!result.error.isEmpty());
            qInfo() << "WinRT notifier unavailable to elevated process. No banner delivered.";
        }
        const auto existing = result.permission;
        identities.setValue(displayNameKey, "Existing display name");
        result = {P::Unknown, {}};
        platform.query(false, receive);
        QCOMPARE(result.permission, existing);
        result = {P::Unknown, {}};
        platform.query(true, receive);
        QCOMPARE(result.permission, existing);
        QCOMPARE(identities.value(displayNameKey).toString(), QStringLiteral("Existing display name"));
        // A quiet test banner exercises real WinRT XML creation, never a microphone.
        if (result.permission == P::Authorized) {
            platform.show("native-test", "SquadSpeak test", "<b>Literal & silent</b>");
            QTRY_VERIFY(winrt::Windows::UI::Notifications::ToastNotificationManager::History().GetHistory(id).Size() > 0);
            const auto delivered = winrt::Windows::UI::Notifications::ToastNotificationManager::History().GetHistory(id).GetAt(0);
            const auto xml = QString::fromWCharArray(delivered.Content().GetXml().c_str());
            QVERIFY(xml.contains("&lt;b&gt;Literal &amp; silent&lt;/b&gt;"));
            QVERIFY(xml.contains("silent=\"true\""));
            winrt::Windows::UI::Notifications::ToastNotificationManager::History().Clear(id);
        }
    }
    void cleanup() {
        identities.remove(testId);
        const auto path = QDir::toNativeSeparators(shortcut).toStdWString();
        if (!DeleteFileW(path.c_str())) QCOMPARE(GetLastError(), DWORD(ERROR_FILE_NOT_FOUND));
    }
};
QTEST_MAIN(WindowsNotificationTests)
#include "windows_notification_tests.moc"
