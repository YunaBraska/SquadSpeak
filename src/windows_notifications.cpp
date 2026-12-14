#include "native_notifications.hpp"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDebug>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QSettings>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUrl>
#include <memory>
#include <windows.h>
#include <roapi.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <propkey.h>
#include <propvarutil.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.UI.Notifications.h>

namespace {
struct Registration {
    const HRESULT apartment = RoInitialize(RO_INIT_SINGLETHREADED);
    const std::wstring id = QGuiApplication::desktopFileName().toStdWString();
    const QString shortcut = QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation)
        + "/" + QCoreApplication::applicationName() + ".lnk";
    ~Registration() { if (SUCCEEDED(apartment)) RoUninitialize(); }
};
}

DesktopNotifications::Platform NativeNotifications::platform() {
    using N = DesktopNotifications;
    using namespace winrt::Windows::UI::Notifications;
    const auto registration = std::make_shared<Registration>();
    return {
        [registration](bool request, N::Reply reply) {
            try {
                if (FAILED(registration->apartment) && registration->apartment != RPC_E_CHANGED_MODE)
                    winrt::check_hresult(registration->apartment);
                winrt::check_hresult(SetCurrentProcessExplicitAppUserModelID(registration->id.c_str()));
                // The portable Windows package has no installer. Register its
                // Start menu shortcut only after the user opts in.
                auto link = winrt::create_instance<IShellLinkW>(CLSID_ShellLink, CLSCTX_INPROC_SERVER);
                auto file = link.as<IPersistFile>();
                const auto shortcut = QDir::toNativeSeparators(registration->shortcut).toStdWString();
                bool registered = false;
                const bool present = GetFileAttributesW(shortcut.c_str()) != INVALID_FILE_ATTRIBUTES;
                if (present && SUCCEEDED(file->Load(shortcut.c_str(), STGM_READ))) {
                    PROPVARIANT value{};
                    const auto store = link.as<IPropertyStore>();
                    if (SUCCEEDED(store->GetValue(PKEY_AppUserModel_ID, &value))) {
                        registered = value.vt == VT_LPWSTR && value.pwszVal && registration->id == value.pwszVal;
                        PropVariantClear(&value);
                    }
                }
                if (!registered && !request) { reply({N::Permission::NotDetermined, {}}); return; }
                if (!registered) {
                    // Even a broken .lnk belongs to its owner. Never save over the final path.
                    if (present) winrt::throw_hresult(E_ACCESSDENIED);
                    const auto directory = QFileInfo(registration->shortcut).absolutePath();
                    if (!QDir().mkpath(directory)) winrt::throw_hresult(E_ACCESSDENIED);
                    QTemporaryDir staging(directory + "/SquadSpeak-XXXXXX");
                    if (!staging.isValid()) winrt::throw_hresult(E_ACCESSDENIED);
                    const auto executable = QDir::toNativeSeparators(QCoreApplication::applicationFilePath()).toStdWString();
                    winrt::check_hresult(link->SetPath(executable.c_str()));
                    const auto store = link.as<IPropertyStore>();
                    PROPVARIANT value{};
                    winrt::check_hresult(InitPropVariantFromString(registration->id.c_str(), &value));
                    const auto saved = store->SetValue(PKEY_AppUserModel_ID, value);
                    PropVariantClear(&value);
                    winrt::check_hresult(saved); winrt::check_hresult(store->Commit());
                    const auto staged = QDir::toNativeSeparators(staging.filePath("SquadSpeak.lnk")).toStdWString();
                    winrt::check_hresult(file->Save(staged.c_str(), FALSE));
                    // MoveFileW also refuses a collision that appeared after the initial check.
                    winrt::check_bool(MoveFileW(staged.c_str(), shortcut.c_str()));
                    SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW | SHCNF_FLUSH, shortcut.c_str(), nullptr);
                }
                if (request) {
                    // WinRT can query the portable app before the shell has indexed its shortcut.
                    QSettings identity(QStringLiteral("HKEY_CURRENT_USER\\Software\\Classes\\AppUserModelId\\")
                                           + QString::fromStdWString(registration->id), QSettings::NativeFormat);
                    if (!identity.contains("DisplayName"))
                        identity.setValue("DisplayName", QCoreApplication::applicationName());
                    if (identity.status() != QSettings::NoError) winrt::throw_hresult(E_ACCESSDENIED);
                }
            } catch (const winrt::hresult_error& error) {
                qWarning() << "Notification registration:" << Qt::hex << quint32(error.code().value);
                reply({N::Permission::Unknown, {}});
                return;
            }
            try {
                const auto setting = ToastNotificationManager::CreateToastNotifier(registration->id).Setting();
                reply({setting == NotificationSetting::Enabled ? N::Permission::Authorized : N::Permission::Denied, {}});
            } catch (const winrt::hresult_error& error) {
                qWarning() << "Notification authorization:" << Qt::hex << quint32(error.code().value);
                // An unavailable notifier is not a user denial. Do not send the user to Settings.
                if (error.code().value == HRESULT_FROM_WIN32(ERROR_NOT_FOUND))
                    reply({N::Permission::Unavailable, QCoreApplication::translate("DesktopNotifications", "Desktop notifications are unavailable.")});
                else
                    reply({N::Permission::Unknown, {}});
            }
        },
        [] { return QDesktopServices::openUrl(QUrl("ms-settings:notifications")); },
        [registration](const QString& id, const QString& title, const QString& body) {
            try {
                auto notifier = ToastNotificationManager::CreateToastNotifier(registration->id);
                if (notifier.Setting() != NotificationSetting::Enabled) return;
                winrt::Windows::Data::Xml::Dom::XmlDocument document;
                const auto xml = QStringLiteral("<toast><visual><binding template=\"ToastGeneric\"><text>%1</text><text>%2</text></binding></visual><audio silent=\"true\"/></toast>")
                    .arg(title.toHtmlEscaped(), body.toHtmlEscaped());
                document.LoadXml(xml.toStdWString());
                ToastNotification notification(document);
                notification.Tag(QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha256).toHex().left(16)).toStdWString());
                notifier.Show(notification);
            } catch (const winrt::hresult_error& error) {
                qWarning() << "Desktop notification:" << Qt::hex << quint32(error.code().value);
            }
        }
    };
}
