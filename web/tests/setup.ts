import '@testing-library/jest-dom/vitest';
import { afterEach } from 'vitest';

/// What a test renders is unmounted when that test ends, in every file.
///
/// Testing Library does it by itself, but only when it finds a GLOBAL `afterEach`
/// as a file imports it, and `globals` is off in vitest.config.ts. So it is given
/// that one function. (Importing its `cleanup` here instead would load React in
/// the ~130 files that render nothing: about 90 ms of CPU each.)
///
/// **What it cost.** A page left mounted keeps its work: without an
/// IntersectionObserver, a `next/link` updates itself 1 ms after it is drawn. When
/// the file ends, Vitest removes `window` one timer later, and the process lives on
/// until the main process answers. If React gets its turn in between, it throws
/// « window is not defined », then « Should not already be working. » once per other
/// page still mounted: every test green, the run red. CI met it once
/// (run 47173451384, tests/support-page.test.tsx, four pages, four errors).
///
/// tests/setup-unmount.test.tsx is the guard. **What it cannot see:** a root made
/// without Testing Library (`createRoot`), and a timer a test starts itself.
Object.assign(globalThis, { afterEach });
