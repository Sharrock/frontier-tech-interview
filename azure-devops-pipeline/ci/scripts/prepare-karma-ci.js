#!/usr/bin/env node
/*
 * prepare-karma-ci.js
 *
 * Why this exists
 * ---------------
 * The unit tests are run with `ng test`, which starts Karma. In the upstream
 * sample application Karma is configured to open a *visible* Chrome window and
 * to watch files forever (`singleRun: true`), which hangs a build agent.
 *
 * The Angular CLI (v6) has no `--karma-config` command line option: the Karma
 * config file is fixed by angular.json
 *   projects.<name>.architect.test.options.karmaConfig
 *
 * So, instead of changing the behaviour of the developer-facing
 * `npm test` command, this script points the "test" target at our CI specific
 * Karma configuration (ci/karma/karma.ci.conf.js) for the duration of the
 * build. Developer machines keep the original config.
 *
 * Usage
 *   node ci/scripts/prepare-karma-ci.js                 # rewire angular.json
 *   node ci/scripts/prepare-karma-ci.js --check         # just report, exit 1 if not set
 *   node ci/scripts/prepare-karma-ci.js --config-path <relative/path>
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoRoot = path.resolve(__dirname, '..', '..');
const angularJsonPath = path.join(repoRoot, 'angular.json');

function arg(name, fallback) {
  const i = process.argv.indexOf(name);
  if (i === -1) {
    return fallback;
  }
  if (i + 1 < process.argv.length && !process.argv[i + 1].startsWith('--')) {
    return process.argv[i + 1];
  }
  return true;
}

const checkOnly = arg('--check', false) === true;
const ciKarmaPath = (arg('--config-path', 'ci/karma/karma.ci.conf.js') + '').replace(/\\/g, '/');

if (!fs.existsSync(angularJsonPath)) {
  console.error(`ERROR: ${angularJsonPath} not found. Run this from the repository root of the Angular application.`);
  process.exit(2);
}

if (!fs.existsSync(path.join(repoRoot, ciKarmaPath))) {
  console.error(`ERROR: CI karma config not found at ${ciKarmaPath} (relative to ${repoRoot}).`);
  console.error('       Did you copy the ci/ folder into the repository root?');
  process.exit(2);
}

const raw = fs.readFileSync(angularJsonPath, 'utf8');
let angular;
try {
  angular = JSON.parse(raw);
} catch (err) {
  console.error(`ERROR: ${angularJsonPath} is not valid JSON: ${err.message}`);
  process.exit(2);
}

// Angular CLI 1.x+ keeps project settings under "projects"; Angular CLI 1.x
// (this sample) calls the build/test/lint block "architect", Angular CLI 6+
// calls the same block "targets".
const projects = angular.projects || {};
const projectName = angular.defaultProject || Object.keys(projects)[0];

if (!projectName) {
  console.error('ERROR: no projects found in angular.json.');
  process.exit(2);
}

const project = projects[projectName];
const testBlock = (project.architect && project.architect.test) || (project.targets && project.targets.test);

if (!testBlock || !testBlock.options) {
  console.error(`ERROR: project "${projectName}" has no test target in angular.json.`);
  process.exit(2);
}

// Remember which key this project uses so we write the file back unchanged apart from karmaConfig.
const blockKey = project.architect && project.architect.test ? 'architect' : 'targets';
const current = testBlock.options.karmaConfig;

console.log(`Angular project      : ${projectName}`);
console.log(`angular.json section : projects.${projectName}.${blockKey}.test.options.karmaConfig`);
console.log(`current karmaConfig  : ${current}`);
console.log(`ci karmaConfig       : ${ciKarmaPath}`);

if (current === ciKarmaPath) {
  console.log('angular.json already points at the CI Karma config - nothing to do.');
  process.exit(0);
}

if (checkOnly) {
  console.error('ERROR: --check was given and angular.json does not point at the CI Karma config.');
  process.exit(1);
}

testBlock.options.karmaConfig = ciKarmaPath;

const json = JSON.stringify(angular, null, 2) + '\n';
const tmp = angularJsonPath + '.tmp';
fs.writeFileSync(tmp, json, 'utf8');
fs.renameSync(tmp, angularJsonPath);

console.log('OK: angular.json updated to use the CI Karma configuration.');
