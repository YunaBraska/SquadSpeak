set_source_files_properties(controls_tests.cpp PROPERTIES
    COMPILE_DEFINITIONS "SQUADSPEAK_VERSION=\"${SQUADSPEAK_VERSION}\"")
# Keep static QML plugin scanning within the test sources. Scanning the
# repository root also reads unrelated QML from local dependency builds.
qt_add_executable(controls_tests controls_tests.cpp
    ../src/ptt_key.cpp ../src/ptt_key.hpp
    ../src/audio_model.cpp ../src/audio_model.hpp ../src/app_feedback.hpp
    ../src/desktop_notifications.cpp ../src/desktop_notifications.hpp)
if(IOS)
    set_source_files_properties(controls_tests.cpp PROPERTIES LANGUAGE OBJCXX)
endif()
if(APPLE)
    # Qt finalizes here, before the parent registers the capture tests.
    # It needs the usage descriptions now to link permission requests.
    set_target_properties(controls_tests PROPERTIES
        MACOSX_BUNDLE_INFO_PLIST "${PROJECT_BINARY_DIR}/ui/Info.plist.in")
elseif(ANDROID)
    set_target_properties(controls_tests PROPERTIES QT_ANDROID_PACKAGE_SOURCE_DIR "${squad_android_package}")
    file(GLOB android_ui_assets "${PROJECT_SOURCE_DIR}/ui/*.qml"
        "${PROJECT_SOURCE_DIR}/ui/*.js" "${PROJECT_SOURCE_DIR}/ui/avatars/*.png")
    qt_add_resources(controls_tests android_ui_tests BIG_RESOURCES PREFIX / BASE "${PROJECT_SOURCE_DIR}"
        FILES "${PROJECT_SOURCE_DIR}/tests/tst_channel_controls.qml" "${PROJECT_SOURCE_DIR}/ui/qmldir" "${PROJECT_SOURCE_DIR}/ui/icons/app.png" ${android_ui_assets})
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

qt_add_executable(notification_tests notification_tests.cpp
    ../src/desktop_notifications.cpp ../src/desktop_notifications.hpp)
target_link_libraries(notification_tests PRIVATE squad_session Qt6::Test)
if(NOT SQUADSPEAK_IOS AND NOT ANDROID)
    add_test(NAME desktop_notifications COMMAND notification_tests)
endif()
