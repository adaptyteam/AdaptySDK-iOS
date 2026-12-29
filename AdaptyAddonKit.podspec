Pod::Spec.new do |s|
  s.name             = 'AdaptyAddonKit'
  s.version          = '4.10.0-SNAPSHOT'
  s.summary          = 'Types an addon of the Adapty SDK is built on.'
  
  s.description    = <<-DESC
  Win back churned subscribers in your iOS app.
  Adapty helps you track business metrics, and lets you run ad campaigns targeted at churned users faster
             DESC
  
  s.homepage          = 'https://adapty.io/'
  s.license           = { :type => 'MIT', :file => 'LICENSE' }
  s.author            = { 'Adapty' => 'contact@adapty.io' }
  s.source            = { :git => 'https://github.com/adaptyteam/AdaptySDK-iOS.git', :tag => s.version.to_s }
  s.documentation_url = "https://docs.adapty.io"
  
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  
  s.swift_version = '6.0'
  
  s.source_files = 'Sources.AddonKit/**/*.swift'
  
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES'
  }
end
  
