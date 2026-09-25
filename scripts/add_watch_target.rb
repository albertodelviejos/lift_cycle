# Adds the Apple Watch companion app target to ios/Runner.xcodeproj.
# Idempotent: running it again leaves the project unchanged.
#   gem install xcodeproj && ruby scripts/add_watch_target.rb
require 'xcodeproj'

PROJECT = File.expand_path('../ios/Runner.xcodeproj', __dir__)
NAME = 'LiftCycleWatch'
BUNDLE_ID = 'com.flutterlab.liftcycle.watchkitapp'

project = Xcodeproj::Project.open(PROJECT)
runner = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target missing'

# Flutter detects a watch companion through <target>/Info.plist; the rest of the
# plist is generated from build settings.
def ensure_info_plist(project, target)
  group = project.main_group.children.find { |g| g.display_name == NAME }
  unless group.files.any? { |f| f.path == 'Info.plist' }
    group.new_file('Info.plist')
  end
  changed = false
  target.build_configurations.each do |config|
    next if config.build_settings['INFOPLIST_FILE'] == "#{NAME}/Info.plist"
    config.build_settings['INFOPLIST_FILE'] = "#{NAME}/Info.plist"
    changed = true
  end
  changed
end

# This project sets iOS-only values at project level (supported platforms,
# Flutter bridging header, search paths, -framework Flutter). The watch target
# must not inherit them.
WATCH_OVERRIDES = {
  'SUPPORTED_PLATFORMS' => 'watchos watchsimulator',
  'SWIFT_OBJC_BRIDGING_HEADER' => '',
  'OTHER_LDFLAGS' => '',
  'FRAMEWORK_SEARCH_PATHS' => '',
  'HEADER_SEARCH_PATHS' => '',
  'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'],
}.freeze

def ensure_overrides(target)
  changed = false
  target.build_configurations.each do |config|
    WATCH_OVERRIDES.each do |key, value|
      next if config.build_settings[key] == value
      config.build_settings[key] = value
      changed = true
    end
  end
  changed
end

if (existing = project.targets.find { |t| t.name == NAME })
  plist = ensure_info_plist(project, existing)
  overrides = ensure_overrides(existing)
  if plist || overrides
    project.save
    puts 'Updated LiftCycleWatch settings'
  end
  # Keep the embed phase ahead of Flutter's embed_and_thin script.
  embed = runner.build_phases.find { |p| p.respond_to?(:name) && p.name == 'Embed Watch Content' }
  thin = runner.build_phases.index { |p| p.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) && p.shell_script.to_s.include?('embed_and_thin') }
  if embed && thin && runner.build_phases.index(embed) > thin
    runner.build_phases.delete(embed)
    runner.build_phases.insert(thin, embed)
    project.save
    puts 'Moved Embed Watch Content before Flutter embed_and_thin'
  else
    puts "#{NAME} already present"
  end
  exit 0
end

watch = project.new_target(:application, NAME, :watchos, '10.0', nil, :swift)
group = project.main_group.new_group(NAME, NAME)
sources = %w[LiftCycleWatchApp.swift WorkoutModel.swift ContentView.swift].map { |f| group.new_file(f) }
watch.add_file_references(sources)
watch.add_resources([group.new_file('Assets.xcassets')])
xcconfig = group.new_file('Watch.xcconfig')

watch.build_configurations.each do |config|
  config.base_configuration_reference = xcconfig
  config.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => BUNDLE_ID,
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'INFOPLIST_KEY_CFBundleDisplayName' => 'Lift Cycle',
    'INFOPLIST_KEY_WKCompanionAppBundleIdentifier' => 'com.flutterlab.liftcycle',
    'INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp' => 'NO',
    'INFOPLIST_KEY_UISupportedInterfaceOrientations' => 'UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown',
    'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME' => 'AccentColor',
    'SWIFT_VERSION' => '5.0',
    'SWIFT_EMIT_LOC_STRINGS' => 'YES',
    'TARGETED_DEVICE_FAMILY' => '4',
    'WATCHOS_DEPLOYMENT_TARGET' => '10.0',
    'SDKROOT' => 'watchos',
    'SKIP_INSTALL' => 'YES',
    'ENABLE_PREVIEWS' => 'YES',
    'CODE_SIGN_STYLE' => 'Automatic',
    'DEVELOPMENT_TEAM' => '3X7T7UA9D4',
  )
end

ensure_info_plist(project, watch)
ensure_overrides(watch)

# Embed the watch app inside the iPhone app, before Flutter's "Thin Binary"
# script to avoid the build-cycle error Xcode reports otherwise.
runner.add_dependency(watch)
embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
embed.name = 'Embed Watch Content'
embed.symbol_dst_subfolder_spec = :products_directory
embed.dst_path = '$(CONTENTS_FOLDER_PATH)/Watch'
build_file = embed.add_file_reference(watch.product_reference, true)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# In this project Flutter's thin/embed script is named "Embed Flutter Frameworks".
thin = runner.build_phases.index do |p|
  p.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) &&
    p.shell_script.to_s.include?('embed_and_thin')
end
runner.build_phases.insert(thin || runner.build_phases.length, embed)

# The phone half of the connection lives in the Runner target.
# The Runner group has no path of its own; its files carry "Runner/…" paths.
runner_group = project.main_group.children.find { |g| g.display_name == 'Runner' && g.is_a?(Xcodeproj::Project::Object::PBXGroup) }
bridge = runner_group.new_reference('Runner/WatchBridge.swift')
runner.add_file_references([bridge])

project.save
puts "Added #{NAME}"
