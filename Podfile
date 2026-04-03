platform :ios, '14.0'
use_frameworks!

workspace 'ArkmateTV'
project 'ArkmateTV.xcodeproj'

target 'ArkmateTV' do
  pod 'MobileVLCKit', '~> 3.5'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      # Keep pod targets on a simulator/device deployment level supported by current Xcode.
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'

      # VLC often requires Bitcode to be disabled
      config.build_settings['ENABLE_BITCODE'] = 'NO'
      
      # Prevent code signing issues in Pods
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
      
      # Keep simulator arm64 enabled so Pods framework is generated for Apple Silicon simulators.
      config.build_settings.delete('EXCLUDED_ARCHS[sdk=iphonesimulator*]')
    end
  end
end
