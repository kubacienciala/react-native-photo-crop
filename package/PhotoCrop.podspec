require 'json'

package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

Pod::Spec.new do |s|
  s.name         = 'PhotoCrop'
  s.version      = package['version']
  s.summary      = package['description']
  s.homepage     = package['homepage']
  s.license      = package['license']
  s.authors      = package['author']
  s.platforms    = { :ios => '16.4' }
  s.source       = { :path => '.' }
  s.source_files = 'ios/**/*.swift'
  s.frameworks   = 'Vision', 'PhotosUI', 'ImageIO'

  load File.join(__dir__, 'nitrogen/generated/ios/PhotoCrop+autolinking.rb')
  add_nitrogen_files(s)

  s.dependency 'React-jsi'
  s.dependency 'React-callinvoker'
  install_modules_dependencies(s)
end
