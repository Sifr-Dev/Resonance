#!/usr/bin/env ruby
# Generates the committed Resonance.xcodeproj from the source tree.
# Run from ios/: ruby tools/generate_project.rb
require 'xcodeproj'
require 'fileutils'

ROOT = File.expand_path('..', __dir__)
PROJECT_PATH = File.join(ROOT, 'Resonance.xcodeproj')
FileUtils.rm_rf(PROJECT_PATH)
project = Xcodeproj::Project.new(PROJECT_PATH, false, 60)

project.root_object.attributes['LastSwiftUpdateCheck'] = '1600'
project.root_object.attributes['LastUpgradeCheck'] = '1600'
project.root_object.attributes['ORGANIZATIONNAME'] = 'Negative'
project.root_object.compatibility_version = 'Xcode 15.0'

def configure(config)
  config.build_settings.merge!(
    'IPHONEOS_DEPLOYMENT_TARGET' => '17.0',
    'SWIFT_VERSION' => '5.0',
    'SWIFT_STRICT_CONCURRENCY' => 'minimal',
    'CLANG_ENABLE_MODULES' => 'YES',
    'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES',
    'TARGETED_DEVICE_FAMILY' => '1,2',
    'CODE_SIGN_STYLE' => 'Automatic',
    'DEVELOPMENT_TEAM' => '',
    'SDKROOT' => 'iphoneos'
  )
end

project.build_configurations.each { |config| configure(config) }

app_group = project.main_group.new_group('App', 'App')
tests_group = project.main_group.new_group('AppTests', 'AppTests')
ui_group = project.main_group.new_group('UITests', 'UITests')

app_target = project.new_target(:application, 'Resonance', :ios, '17.0')
app_target.product_reference.name = 'Resonance.app'
app_target.build_configurations.each do |config|
  configure(config)
  config.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.resonance.observability',
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'INFOPLIST_FILE' => 'App/Info.plist',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'MARKETING_VERSION' => '0.1.0',
    'CURRENT_PROJECT_VERSION' => '1',
    'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME' => 'AccentColor',
    'ENABLE_PREVIEWS' => 'YES',
    'SWIFT_EMIT_LOC_STRINGS' => 'YES',
    'SUPPORTS_MACCATALYST' => 'NO',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks'
  )
end

app_sources = Dir.glob(File.join(ROOT, 'App', '**', '*.swift')).sort.map do |path|
  relative = path.sub(File.join(ROOT, 'App') + '/', '')
  app_group.new_file(relative)
end
app_target.add_file_references(app_sources)

assets = app_group.new_file('Assets.xcassets')
privacy = app_group.new_file('PrivacyInfo.xcprivacy')
app_target.add_resources([assets, privacy])

strings = app_group.new_variant_group('Localizable.strings')
strings.new_file('en.lproj/Localizable.strings')
strings.new_file('ar.lproj/Localizable.strings')
app_target.add_resources([strings])

# Local Swift package products
package = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = '.'
project.root_object.package_references << package

def link_package_product(project, target, package, name)
  dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dependency.package = package
  dependency.product_name = name
  target.package_product_dependencies << dependency
  build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  build_file.product_ref = dependency
  target.frameworks_build_phase.files << build_file
end

link_package_product(project, app_target, package, 'ResonanceCore')
link_package_product(project, app_target, package, 'ResonanceData')
link_package_product(project, app_target, package, 'ResonanceTheme')

unit_target = project.new_target(:unit_test_bundle, 'ResonanceTests', :ios, '17.0')
unit_target.build_configurations.each do |config|
  configure(config)
  config.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.resonance.observability.tests',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'TEST_HOST' => '$(BUILT_PRODUCTS_DIR)/Resonance.app/Resonance',
    'BUNDLE_LOADER' => '$(TEST_HOST)',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks @loader_path/Frameworks'
  )
end
unit_sources = Dir.glob(File.join(ROOT, 'AppTests', '**', '*.swift')).sort.map do |path|
  tests_group.new_file(path.sub(File.join(ROOT, 'AppTests') + '/', ''))
end
unit_target.add_file_references(unit_sources)
unit_target.add_dependency(app_target)
link_package_product(project, unit_target, package, 'ResonanceCore')
link_package_product(project, unit_target, package, 'ResonanceData')

ui_target = project.new_target(:ui_test_bundle, 'ResonanceUITests', :ios, '17.0')
ui_target.build_configurations.each do |config|
  configure(config)
  config.build_settings.merge!(
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.resonance.observability.uitests',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'TEST_TARGET_NAME' => 'Resonance',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks @loader_path/Frameworks'
  )
end
ui_sources = Dir.glob(File.join(ROOT, 'UITests', '**', '*.swift')).sort.map do |path|
  ui_group.new_file(path.sub(File.join(ROOT, 'UITests') + '/', ''))
end
ui_target.add_file_references(ui_sources)
ui_target.add_dependency(app_target)

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app_target)
scheme.add_test_target(unit_target)
scheme.add_test_target(ui_target)
scheme.set_launch_target(app_target)
scheme.save_as(project.path, 'Resonance', true)

project.save
puts "generated #{PROJECT_PATH}"
