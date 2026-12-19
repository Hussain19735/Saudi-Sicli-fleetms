import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.saudisicli.fleet',
  appName: 'سيكلي السعودية',
  webDir: 'www',
  server: {
    url: 'https://saudi-sicli-fleet-preview.onrender.com',
    cleartext: false,
    allowNavigation: ['saudi-sicli-fleet-preview.onrender.com']
  },
  android: { allowMixedContent: false },
  ios: { contentInset: 'automatic' },
  plugins: {
    SplashScreen: {
      launchShowDuration: 1500,
      backgroundColor: '#ffffff',
      showSpinner: false
    },
    StatusBar: { style: 'LIGHT', backgroundColor: '#dc2626' }
  }
};

export default config;
