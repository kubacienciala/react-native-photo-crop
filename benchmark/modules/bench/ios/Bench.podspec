Pod::Spec.new do |s|
  s.name = 'Bench'
  s.version = '1.0.0'
  s.summary = 'Bench'
  s.homepage = 'https://example.invalid'
  s.license = 'MIT'
  s.author = 'x'
  s.platforms = { :ios => '16.4' }
  s.source = { :path => '.' }
  s.source_files = '*.swift'
  s.dependency 'ExpoModulesCore'
end
