import './style.css';
import { Capacitor } from '@capacitor/core';
// @capgo/capacitor-updater has no Capacitor 9 release yet. No-op stand-in for the example app until it does.
const CapacitorUpdater = {
  notifyAppReady: async () => undefined,
};
import { CapgoFilePicker } from '@capgo/capacitor-file-picker';

const output = document.getElementById('output');
const setOutput = (value) => {
  output.textContent = typeof value === 'string' ? value : JSON.stringify(value, null, 2);
};

const summary = document.getElementById('summary');
const copyTimeoutInput = document.getElementById('copy-timeout');

// Short, stable lines so end to end flows can assert on counts, order, failure reasons and names.
const describeResult = (result) => {
  const files = result?.files ?? [];
  const failures = result?.failures ?? [];
  const lines = [`Result: files=${files.length} failures=${failures.length}`];
  files.forEach((file, position) => {
    lines.push(`file ${position}: name=${file.name} size=${file.size}`);
  });
  failures.forEach((failure) => {
    lines.push(`failure ${failure.index}: reason=${failure.reason} name=${failure.name || '(none)'}`);
  });
  return lines;
};

// One element per line so each line is its own accessibility node.
const setSummary = (lines) => {
  summary.replaceChildren(
    ...(Array.isArray(lines) ? lines : [lines]).map((line) => {
      const element = document.createElement('p');
      element.textContent = line;
      return element;
    }),
  );
};

const readCopyTimeout = () => {
  // valueAsNumber understands number input notation such as 1e3. Empty input is NaN.
  const value = copyTimeoutInput.valueAsNumber;
  return Number.isInteger(value) && value > 0 ? value : undefined;
};

const runPick = async (pick, options) => {
  setSummary('Picking...');
  try {
    const result = await pick(options);
    setOutput(result);
    setSummary(describeResult(result));
  } catch (error) {
    setOutput(`Error: ${error?.message ?? error}`);
    setSummary(`Error: ${error?.message ?? error}`);
  }
};

document.getElementById('pick-files').addEventListener('click', () => {
  runPick((options) => CapgoFilePicker.pickFiles(options), {
    types: ['*/*'],
    limit: 5,
    copyTimeoutMs: readCopyTimeout(),
  });
});

document.getElementById('pick-files-short').addEventListener('click', () => {
  runPick((options) => CapgoFilePicker.pickFiles(options), { types: ['*/*'], limit: 5, copyTimeoutMs: 1 });
});

document.getElementById('pick-media').addEventListener('click', () => {
  runPick((options) => CapgoFilePicker.pickMedia(options), { limit: 5, copyTimeoutMs: readCopyTimeout() });
});

document.getElementById('pick-media-short').addEventListener('click', () => {
  runPick((options) => CapgoFilePicker.pickMedia(options), { limit: 5, copyTimeoutMs: 1 });
});

document.getElementById('get-version').addEventListener('click', async () => {
  try {
    setOutput(await CapgoFilePicker.getPluginVersion());
  } catch (error) {
    setOutput(`Error: ${error?.message ?? error}`);
  }
});

if (Capacitor.isNativePlatform()) {
  CapacitorUpdater.notifyAppReady().catch((error) => console.error('Capgo notifyAppReady failed', error));
}
