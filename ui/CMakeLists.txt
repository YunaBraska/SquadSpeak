set_source_files_properties(../src/main.cpp ../src/headless.cpp PROPERTIES
    COMPILE_DEFINITIONS "SQUADSPEAK_VERSION=\"${SQUADSPEAK_VERSION}\"")
qt_add_executable(squadspeak MACOSX_BUNDLE ../src/main.cpp ../src/scene_batch.cpp ../src/headless.cpp ../src/headless.hpp ../src/audio_engine.cpp ../src/audio_engine.hpp ../src/audio_model.cpp ../src/audio_model.hpp ../src/app_feedback.hpp ../src/ptt_key.cpp ../src/ptt_key.hpp ../src/tray_menu.cpp ../src/tray_menu.hpp)
if(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    set_source_files_properties(../src/main.cpp PROPERTIES LANGUAGE OBJCXX)
    target_link_libraries(squadspeak PRIVATE "-framework AppKit")
    # The generated QML units all parse the same engine declarations.
    # Do not inject C++ headers into the Objective-C++ entry point.
    target_precompile_headers(squadspeak PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:<QtQml/QQmlEngine$<ANGLE-R>>")
endif()
set_target_properties(squadspeak PROPERTIES LINKER_LANGUAGE CXX)
set(squad_qml_files Theme.qml PanelWindow.qml PanelDialog.qml TextToolTip.qml ActionButton.qml MenuAction.qml EntryField.qml ChoiceBox.qml OptionCheck.qml Glyph.qml ProviderIcon.qml AudioSettings.qml Channels.qml Studio.qml StudioButton.qml StudioPickerRow.qml StudioBuilder.qml StudioPets.qml StudioArt.js SceneCanvas.qml SceneMotion.qml ChatPanel.qml GameCard.qml GamePane.qml GameHelp.qml GameExample.qml GameBoard.qml ArcadeInfo.js ArcadeFunkenArt.js ArcadeScenery.js ArcadeAvatar.qml ArcadeIdentity.qml ArcadeBoard.qml ArcadeKey.qml CardFrame.qml ArcadeToken.qml ArcadeBurst.qml StrategyUnit.qml ArcadeFigure.qml ArcadeFigures.js UnitHealth.qml ElementsBoard.qml ArcadeViewport.qml ArcadeLandscape.qml TreasureTable.qml ArcadePane.qml ArcadeResults.qml ArcadePicker.qml ArcadeBanner.qml ArcadeCorners.qml CloudBoard.qml FrontierBoard.qml FrontierArt.js FrontierTerrain.js StormBoard.qml StormScenery.js EchoBoard.qml FunkenBoard.qml ConvoyBoard.qml ConvoyArt.js EchoPuzzle.qml IslandScenery.js IslandBoard.qml ForestBoard.qml CrystalHealth.qml LootBoard.qml LootCard.qml TrailBoard.qml NeonBoard.qml PulseArt.js BlackoutArt.js ArenaArt.js RelicBoard.qml SketchPaper.qml PartyBoard.qml ElementsIcon.qml VoiceAvatar.qml AvatarAtlas.js SettingSlider.qml SettingToggle.qml SpectrumView.qml ScreenPanel.qml)
set(squad_resource_files icons/app.png icons/teamspeak.png icons/mumble.png avatars/mossling.png avatars/courier.png avatars/mechanic.png avatars/system.png avatars/system-animated.png
    avatars/ember-dragon.png
    avatars/moon-owl.png
    avatars/mushroom-sage.png
    avatars/coral-diver.png
    avatars/clockwork-beetle.png
    avatars/crystal-golem.png
    avatars/cloud-shepherd.png
    avatars/star-moth.png
    avatars/lantern-ghost.png
    avatars/desert-fennec.png
    avatars/octopus-pilot.png
    avatars/snail-captain.png
    avatars/orchid-mantis.png
    avatars/comet-axolotl.png
    avatars/frost-yeti.png
    avatars/raccoon-alchemist.png
    avatars/sunflower-knight.png
    games/elements/fire.png
    games/elements/water.png
    games/elements/ice.png
    games/elements/core.png
    games/elements/trap.png
    games/elements/hidden.png
    games/arcade/12.png
    games/arcade/13.png
    games/arcade/banner-cloud.png
    games/arcade/banner-draw.png
    games/arcade/banner-elements.png
    games/arcade/banner-forest.png
    games/arcade/banner-islands.png
    games/arcade/banner-loot.png
    games/arcade/banner-neon.png
    games/arcade/banner-relic.png
    games/arcade/banner-trail.png
    games/arcade/banner-word.png
)
if(ANDROID)
    list(APPEND squad_resource_files icons/symbols.ttf)
endif()
foreach(squad_file IN LISTS squad_qml_files squad_resource_files)
    set_source_files_properties("${squad_file}" PROPERTIES QT_RESOURCE_ALIAS "ui/${squad_file}")
endforeach()
set_source_files_properties(Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(squadspeak URI SquadSpeak VERSION 1.0
    QML_FILES ${squad_qml_files})
qt_add_resources(squadspeak portraits BIG_RESOURCES
    PREFIX "/qt/qml/SquadSpeak" FILES ${squad_resource_files})
target_link_libraries(squadspeak PRIVATE squad_notifications squad_video squad_radio squad_audio squad_session squad_content squad_language Qt6::Widgets Qt6::Quick Qt6::QuickControls2 Qt6::Multimedia ${squad_ptt_platform_libraries})
if(IOS OR ANDROID)
    target_sources(squadspeak PRIVATE ../src/arcade_tilt.cpp ../src/arcade_tilt.hpp)
    if(IOS)
        set_source_files_properties(../src/arcade_tilt.cpp PROPERTIES LANGUAGE OBJCXX COMPILE_OPTIONS "-fobjc-arc")
        target_link_libraries(squadspeak PRIVATE squad_ios_accessibility "-framework CoreMotion")
    endif()
endif()
if(NOT IOS)
    add_dependencies(squadspeak squad_image_worker)
endif()
if(TARGET squad_updater)
    target_sources(squadspeak PRIVATE ../src/app_updates.mm ../src/app_updates.hpp)
    target_link_libraries(squadspeak PRIVATE squad_updater)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    target_sources(squadspeak PRIVATE ../src/system_appearance_linux.cpp ../src/system_appearance.hpp)
    target_link_libraries(squadspeak PRIVATE Qt6::DBus)
endif()
if(APPLE)
    set(squad_bundle_localizations "")
    foreach(language en ${squad_languages})
        # App Store Connect rejects cnr as a native iOS localization. Its Qt catalog ships separately.
        if(IOS AND language STREQUAL "cnr")
            continue()
        endif()
        string(APPEND squad_bundle_localizations "<string>${language}</string>")
        set(permission_text "i18n/${language}.lproj/InfoPlist.strings")
        # Xcode's resource copy already supplies the .lproj level.
        set(permission_location "Resources")
        if(NOT CMAKE_GENERATOR STREQUAL "Xcode")
            string(APPEND permission_location "/${language}.lproj")
        endif()
        set_source_files_properties("${permission_text}" PROPERTIES MACOSX_PACKAGE_LOCATION "${permission_location}")
        target_sources(squadspeak PRIVATE "${permission_text}")
    endforeach()
    target_sources(squadspeak PRIVATE ../src/system_appearance.mm ../src/system_appearance.hpp)
    set_source_files_properties(../src/system_appearance.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
    set(squad_icon_build "${CMAKE_CURRENT_BINARY_DIR}/app-icon")
    if(NOT IOS OR CMAKE_GENERATOR STREQUAL "Xcode")
        configure_file(icons/AppIcon.icon/icon.json "${squad_icon_build}/AppIcon.icon/icon.json" COPYONLY)
        configure_file(icons/app-source.png "${squad_icon_build}/AppIcon.icon/Assets/app-source.png" COPYONLY)
    endif()
    if(IOS AND CMAKE_GENERATOR STREQUAL "Xcode")
        # Xcode compiles the same artwork for both device families and merges the icon plist.
        set(squad_bundle_icon "${squad_icon_build}/AppIcon.icon")
        set_source_files_properties("${squad_bundle_icon}" PROPERTIES
            XCODE_EXPLICIT_FILE_TYPE folder.iconcomposer.icon)
        set_target_properties(squadspeak PROPERTIES
            XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME AppIcon
            XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_STANDALONE_ICON_BEHAVIOR all)
    elseif(IOS)
        set(squad_bundle_icon icons/app.png)
    else()
        set(squad_bundle_icon icons/app.icns)
        # Compile the existing artwork as a native icon stack. Keep app.icns for
        # older macOS releases, and let LaunchServices own the Dock appearance.
        add_custom_command(OUTPUT "${squad_icon_build}/compiled/Assets.car"
            COMMAND ${CMAKE_COMMAND} -E make_directory "${squad_icon_build}/compiled"
            COMMAND xcrun actool "${squad_icon_build}/AppIcon.icon"
                --compile "${squad_icon_build}/compiled" --platform macosx --target-device mac
                --minimum-deployment-target "${CMAKE_OSX_DEPLOYMENT_TARGET}" --app-icon AppIcon
                --output-partial-info-plist "${squad_icon_build}/compiled/icon.plist" --warnings --notices
            DEPENDS "${squad_icon_build}/AppIcon.icon/icon.json"
                "${squad_icon_build}/AppIcon.icon/Assets/app-source.png"
            BYPRODUCTS "${squad_icon_build}/compiled/AppIcon.icns" "${squad_icon_build}/compiled/icon.plist"
            VERBATIM)
        set_source_files_properties("${squad_icon_build}/compiled/Assets.car" PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
        target_sources(squadspeak PRIVATE "${squad_icon_build}/compiled/Assets.car")
    endif()
    set_source_files_properties(${squad_bundle_icon} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
    target_sources(squadspeak PRIVATE ${squad_bundle_icon})
    if(NOT IOS)
        # macdeployqt rewrites codec paths when creating the desktop package.
        set_property(TARGET squadspeak PROPERTY INSTALL_RPATH
            "@executable_path/../Frameworks;${OPUS_LIBRARY_DIRS};${SAMPLERATE_LIBRARY_DIRS}")
        add_custom_command(TARGET squadspeak POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy "$<TARGET_FILE:squad_image_worker>"
                "$<TARGET_BUNDLE_DIR:squadspeak>/Contents/MacOS/squad_image_worker")
    endif()
endif()
if(WIN32)
    target_sources(squadspeak PRIVATE icons/app.rc ../src/windows.manifest)
    target_include_directories(squadspeak PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/icons")
endif()
if(ANDROID)
    if(PROJECT_VERSION_MINOR GREATER 999 OR PROJECT_VERSION_PATCH GREATER 999)
        message(FATAL_ERROR "Android release versions require minor and patch components below 1000.")
    endif()
    math(EXPR squad_android_version_code "${PROJECT_VERSION_MAJOR} * 1000000 + ${PROJECT_VERSION_MINOR} * 1000 + ${PROJECT_VERSION_PATCH}")
    if(squad_android_version_code LESS 1 OR squad_android_version_code GREATER 2100000000)
        message(FATAL_ERROR "SQUADSPEAK_VERSION cannot produce a valid Android version code.")
    endif()
    set_target_properties(squadspeak PROPERTIES
        QT_ANDROID_PACKAGE_NAME "app.squadspeak.mobile"
        QT_ANDROID_APP_NAME "SquadSpeak"
        QT_ANDROID_MIN_SDK_VERSION "${ANDROID_PLATFORM_LEVEL}"
        QT_ANDROID_TARGET_SDK_VERSION 36
        QT_ANDROID_VERSION_NAME "${SQUADSPEAK_NUMERIC_VERSION}"
        QT_ANDROID_VERSION_CODE "${squad_android_version_code}"
        QT_ANDROID_APP_ICON "@drawable/icon"
        QT_ANDROID_PACKAGE_SOURCE_DIR "${squad_android_package}"
        QT_ANDROID_EXTRA_LIBS "${squad_android_libraries}")
endif()
# Direct downloads retain their established identifier. Store packaging supplies
# the registered Store identifier so it can share one App Store record across
# macOS, iPhone and iPad without migrating direct-install user data.
set(SQUADSPEAK_BUNDLE_ID "app.squadspeak.desktop" CACHE STRING "Application bundle identifier")
if(NOT SQUADSPEAK_BUNDLE_ID MATCHES "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$")
    message(FATAL_ERROR "SQUADSPEAK_BUNDLE_ID must be a dotted application identifier.")
endif()

# Qt reads this template before CMake generates the bundle to link both the
# permission plugin and its request entrypoint. Expand XML fragments now while
# leaving CMake's ${MACOSX_BUNDLE_*} placeholders for bundle generation.
if(IOS)
    set(squad_platform_plist "<key>CFBundleDisplayName</key><string>SquadSpeak</string>
        <key>LSRequiresIPhoneOS</key><true/>
        <key>NSMotionUsageDescription</key><string>SquadSpeak uses tilt locally to move light and scenery in games and the office.</string>
        <key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
        <key>UILaunchScreen</key><dict/>
        <key>UISupportedInterfaceOrientations</key><array>
            <string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string>
            <string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
        <key>UIBackgroundModes</key><array><string>audio</string></array>")
    if(CMAKE_GENERATOR STREQUAL "Xcode")
        # Disclose the transitive video APIs without auto-linking Qt's camera permission plugin.
        # Generated plists take their identity and versions from Xcode settings.
        set_target_properties(squadspeak PROPERTIES
            XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE YES
            XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${SQUADSPEAK_BUNDLE_ID}"
            XCODE_ATTRIBUTE_MARKETING_VERSION "${PROJECT_VERSION}"
            XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION "${SQUADSPEAK_APPLE_BUILD_NUMBER}"
            XCODE_ATTRIBUTE_INFOPLIST_KEY_NSCameraUsageDescription
            "SquadSpeak uses its media library for audio. SquadSpeak does not access the camera.")
    else()
        string(APPEND squad_platform_plist "<key>CFBundleIconFiles</key><array><string>app.png</string></array>")
    endif()
    set_target_properties(squadspeak PROPERTIES XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2")
else()
    set(squad_platform_plist "<key>CFBundleIconFile</key><string>app.icns</string>
        <key>CFBundleIconName</key><string>AppIcon</string>
        <key>LSApplicationCategoryType</key><string>public.app-category.social-networking</string>
        <key>LSUIElement</key><true/>
        <key>LSMinimumSystemVersion</key><string>\${CMAKE_OSX_DEPLOYMENT_TARGET}</string>")
endif()
configure_file(../src/Info.plist.in "${CMAKE_CURRENT_BINARY_DIR}/Info.plist.in" @ONLY)
set_target_properties(squadspeak PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${PROJECT_BINARY_DIR}"
    MACOSX_BUNDLE_GUI_IDENTIFIER "${SQUADSPEAK_BUNDLE_ID}"
    MACOSX_BUNDLE_BUNDLE_NAME "SquadSpeak"
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_BINARY_DIR}/Info.plist.in")
if(IOS)
    squad_ios_simulator_identity(squadspeak)
endif()
