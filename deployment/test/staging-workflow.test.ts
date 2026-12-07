import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const yaml = require('js-yaml');
const directory = join(__dirname, '../../.github/workflows');
const workflows = readdirSync(directory).filter(file => file.endsWith('.yml')).map(file =>
  yaml.load(readFileSync(join(directory, file), 'utf8'))
);
const staging = workflows.find(workflow => workflow.name === 'Deploy-Staging');

test('PRs and master pushes have one shared test caller', () => {
  expect(workflows.filter(workflow => workflow.on.pull_request)).toEqual([staging]);
  expect(workflows.filter(workflow => workflow.on.push)).toEqual([staging]);
  expect(staging.jobs.tests.uses).toBe('./.github/workflows/test-suite.yml');
  expect(staging.on.push.branches).toEqual(['master']);
});

test('staging deployment queues cannot cancel another PR required test run', () => {
  expect(staging.concurrency).toBeUndefined();
  expect(staging.jobs.tests.concurrency).toBeUndefined();
  expect(staging.jobs.deploy.needs).toBe('tests');
  expect(staging.jobs.deploy.uses).toBe('./.github/workflows/deploy-app.yml');
  expect(staging.jobs.deploy.concurrency).toEqual({
    group: 'deploy-staging',
    'cancel-in-progress': false,
    queue: 'max',
  });
});
