/*
 * karma.ci.conf.js  -  Karma configuration used ONLY by the CI pipeline.
 *
 * It loads the project's own karma.conf.js (so it can never drift away from it)
 * and then overrides just the parts that do not work on a headless build agent:
 *
 *   - no visible browser window, no sandbox, no shared /dev/shm problems
 *   - run once and exit (the project file sets autoWatch/singleRun true)
 *   - machine readable output: Cobertura coverage + JUnit test results
 *
 * angular.json is pointed at this file by ci/scripts/prepare-karma-ci.js, so
 * developers keep using the original karma.conf.js on their machines.
 *
 * If you upgrade Angular, leave this file alone: it only adds CI defaults.
 */

'use strict';

const path = require('path');

// The project's own configuration. Path is relative to this file, and assumes
// the ci/ folder sits in the repository root of the Angular application.
const projectKarmaConfig = require(path.join(__dirname, '..', '..', 'karma.conf.js'));

// karma-junit-reporter is not a dependency of the (2018) sample application.
// The pipeline installs it with `npm install --no-save` before running tests.
// If it is missing we simply skip the reporter instead of failing the run.
function tryRequire(request) {
  try {
    return require(request);
  } catch (err) {
    return null;
  }
}

const karmaJunit = tryRequire('karma-junit-reporter');

module.exports = function (config) {
  // 1. Start from the developer configuration ...
  projectKarmaConfig(config);

  // 2. ... then apply CI overrides (karma merges/replaces the keys given here).
  const ci = {
    basePath: '',
    // Keep stdout small and parseable in build logs.
    colors: false,
    autoWatch: false,
    singleRun: true,
    restartOnFileChange: false,
    concurrency: 1,
    browsers: ['ChromeHeadlessNoSandbox'],
    customLaunchers: {
      ChromeHeadlessNoSandbox: {
        base: 'ChromeHeadless',
        flags: [
          '--no-sandbox',
          '--disable-gpu',
          '--disable-dev-shm-usage',
          '--remote-debugging-port=0',
        ],
      },
    },
    reporters: ['progress', 'coverage-istanbul'],
    coverageIstanbulReporter: {
      dir: path.join(__dirname, '..', '..', 'coverage'),
      reports: ['html', 'lcovonly', 'cobertura'],
      fixWebpackSourcePaths: true,
      'report-config': {
        html: { subdir: '.' },
      },
    },
    browserNoActivityTimeout: 120000,
    browserDisconnectTolerance: 2,
    browserDisconnectTimeout: 30000,
  };

  const reporters = ci.reporters.slice();
  const plugins = ['karma-*'];

  if (karmaJunit) {
    reporters.push('junit');
    plugins.push(karmaJunit);
    ci.junitReporter = {
      outputDir: 'test-results',
      outputFile: 'karma-junit.xml',
      suite: 'unit',
      useBrowserName: false,
    };
  } else {
    // eslint-disable-next-line no-console
    console.log('[karma.ci.conf.js] karma-junit-reporter not installed - JUnit results will be skipped');
  }

  ci.reporters = reporters;

  // Make sure the plugins the project config needs are still loaded. The
  // 'karma-*' wildcard picks up everything installed in node_modules.
  ci.plugins = plugins.concat([
    require('@angular-devkit/build-angular/plugins/karma'),
  ]);

  config.set(ci);
};
