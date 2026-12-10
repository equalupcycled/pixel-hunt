# Adds a throwaway XCUITest target (AppUITests) + shared scheme "AppReviewRecording" to ios/App/App.xcodeproj.
# Used ONLY by the Codemagic workflow ios-sim-recording on a CI checkout; never committed back. Simulator only, no signing.
require 'xcodeproj'
root = File.expand_path('../..', __dir__)
proj_path = File.join(root, 'ios/App/App.xcodeproj')
proj = Xcodeproj::Project.open(proj_path)
app = proj.targets.find { |t| t.name == 'App' } or abort('App target not found')
abort('AppUITests already exists') if proj.targets.any? { |t| t.name == 'AppUITests' }

t = proj.new_target(:ui_test_bundle, 'AppUITests', :ios, '15.0')
group = proj.main_group.find_subpath('AppUITests', true)
src = File.join(root, 'ios/App/AppUITests/ReviewRecordingUITests.swift')
require 'fileutils'
FileUtils.mkdir_p(File.dirname(src))
FileUtils.cp(File.join(__dir__, 'ReviewRecordingUITests.swift'), src)
ref = group.new_reference(src)
t.add_file_references([ref])
t.add_dependency(app)
t.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.cachebrands.pixelhunt.uitests'
  s['TEST_TARGET_NAME'] = 'App'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['CODE_SIGN_STYLE'] = 'Manual'
  s['CODE_SIGN_IDENTITY'] = ''
  s['CODE_SIGNING_ALLOWED'] = 'NO'
  s['DEVELOPMENT_TEAM'] = ''
end
# test target attributes so Xcode knows what it tests
attrs = proj.root_object.attributes['TargetAttributes'] ||= {}
attrs[t.uuid] = { 'CreatedOnToolsVersion' => '16.0', 'TestTargetID' => app.uuid }
proj.save

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(t)
scheme.set_launch_target(app)
scheme.test_action.build_configuration = 'Debug'
scheme.save_as(proj_path, 'AppReviewRecording', true)
puts "Added AppUITests target + shared scheme AppReviewRecording"
