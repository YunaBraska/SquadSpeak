#pragma once

#include "desktop_notifications.hpp"

// Native banners obey system policy. AppFeedback owns all event sounds.
namespace NativeNotifications {
DesktopNotifications::Platform platform();
}
