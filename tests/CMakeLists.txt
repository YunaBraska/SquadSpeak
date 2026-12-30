set_source_files_properties(controls_tests.cpp PROPERTIES
    COMPILE_DEFINITIONS "SQUADSPEAK_VERSION=\"${SQUADSPEAK_VERSION}\"")
# Keep static QML plugin scanning within the test sources. Scanning the
# repository root also reads unrelated QML from local dependency builds.
qt_add_executable(controls_tests controls_tests.cpp ../src/scene_batch.cpp
    ../src/ptt_key.cpp ../src/ptt_key.hpp
    ../src/audio_engine.cpp ../src/audio_engine.hpp ../src/audio_model.cpp ../src/audio_model.hpp ../src/app_feedback.hpp
    ../src/desktop_notifications.cpp ../src/desktop_notifications.hpp)
if(IOS)
    target_link_libraries(controls_tests PRIVATE squad_ios_accessibility)
    set_source_files_properties(controls_tests.cpp PROPERTIES LANGUAGE OBJCXX)
endif()
if(APPLE)
    # Qt finalizes here, before the parent registers the capture tests.
    # It needs the usage descriptions now to link permission requests.
    set_target_properties(controls_tests PROPERTIES
        MACOSX_BUNDLE_INFO_PLIST "${PROJECT_BINARY_DIR}/ui/Info.plist.in")
elseif(ANDROID)
    set_target_properties(controls_tests PROPERTIES QT_ANDROID_PACKAGE_SOURCE_DIR "${squad_android_package}")
    # Exercise exactly the components and artwork that ship in the app.
    get_directory_property(android_ui_assets DIRECTORY "${PROJECT_SOURCE_DIR}/ui" DEFINITION squad_qml_files)
    get_directory_property(art DIRECTORY "${PROJECT_SOURCE_DIR}/ui" DEFINITION squad_resource_files)
    list(APPEND android_ui_assets ${art})
    list(TRANSFORM android_ui_assets PREPEND "${PROJECT_SOURCE_DIR}/ui/")
    qt_add_resources(controls_tests android_ui_tests BIG_RESOURCES PREFIX / BASE "${PROJECT_SOURCE_DIR}"
        FILES "${PROJECT_SOURCE_DIR}/tests/tst_channel_controls.qml" "${PROJECT_SOURCE_DIR}/tests/ArcadeScenarios.js"
            "${PROJECT_SOURCE_DIR}/ui/qmldir"
            ${android_ui_assets})
endif()
set_target_properties(controls_tests PROPERTIES LINKER_LANGUAGE CXX RUNTIME_OUTPUT_DIRECTORY "${PROJECT_BINARY_DIR}")
if(QT6_IS_SHARED_LIBS_BUILD AND NOT ANDROID)
    set_property(TARGET controls_tests PROPERTY QT_QML_MODULE_NO_IMPORT_SCAN TRUE)
else()
    set_property(TARGET controls_tests PROPERTY QT_QML_IMPORT_SCANNER_EXTRA_ROOT_PATHS "${PROJECT_SOURCE_DIR}/ui")
endif()
target_link_libraries(controls_tests PRIVATE squad_video squad_radio squad_audio
    squad_session squad_content squad_language Qt6::QuickTest Qt6::QuickControls2
    Qt6::Multimedia ${squad_ptt_platform_libraries})
if(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    target_link_libraries(controls_tests PRIVATE "-framework CoreAudio")
endif()

qt_add_executable(notification_tests notification_tests.cpp)
target_link_libraries(notification_tests PRIVATE squad_notifications Qt6::Test)
if(ANDROID)
    # Deployment settings are finalized when this directory ends.
    set_target_properties(notification_tests PROPERTIES QT_ANDROID_PACKAGE_SOURCE_DIR "${squad_android_package}")
endif()
if(NOT SQUADSPEAK_IOS AND NOT ANDROID)
    add_test(NAME desktop_notifications COMMAND notification_tests)
endif()

if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    qt_add_executable(linux_notification_tests linux_notification_tests.cpp)
    target_link_libraries(linux_notification_tests PRIVATE squad_notifications Qt6::DBus Qt6::Gui Qt6::Test)
    find_program(SQUAD_DBUS_RUN_SESSION dbus-run-session REQUIRED)
    add_test(NAME linux_notifications COMMAND "${SQUAD_DBUS_RUN_SESSION}" -- $<TARGET_FILE:linux_notification_tests>)
    set_tests_properties(linux_notifications PROPERTIES TIMEOUT 30 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    qt_add_executable(linux_appearance_tests linux_appearance_tests.cpp ../src/system_appearance_linux.cpp)
    target_link_libraries(linux_appearance_tests PRIVATE Qt6::DBus Qt6::Gui Qt6::Qml Qt6::Test)
    add_test(NAME linux_appearance COMMAND "${SQUAD_DBUS_RUN_SESSION}" -- $<TARGET_FILE:linux_appearance_tests>)
    set_tests_properties(linux_appearance PROPERTIES TIMEOUT 30 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
if(WIN32)
    qt_add_executable(windows_notification_tests windows_notification_tests.cpp)
    target_link_libraries(windows_notification_tests PRIVATE squad_notifications Qt6::Gui Qt6::Test windowsapp shell32 propsys)
    add_test(NAME windows_notifications COMMAND windows_notification_tests)
    set_tests_properties(windows_notifications PROPERTIES TIMEOUT 30)
endif()
if(ANDROID)
    qt_add_executable(android_notification_tests android_notification_tests.cpp)
    target_link_libraries(android_notification_tests PRIVATE squad_notifications Qt6::Gui Qt6::Test)
    set_target_properties(android_notification_tests PROPERTIES QT_ANDROID_PACKAGE_SOURCE_DIR "${squad_android_package}")
endif()
