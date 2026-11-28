import pureScanTest, { pureScanIntegrationTest } from './PureScan.test';

export default function testsuite() {
  pureScanTest();
  pureScanIntegrationTest();
}
