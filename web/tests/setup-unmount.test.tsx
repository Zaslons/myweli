import { render, screen } from '@testing-library/react';
import { useState } from 'react';
import { describe, expect, it } from 'vitest';

/// The guard on tests/setup.ts: what a test renders is gone when that test ends, with
/// whatever React still had queued for it. **This file must never call `cleanup`**: it
/// has to fail the day the shared setup stops unmounting. setup.ts says what that costs.

const draws: Record<string, number> = {};
let update = () => {};

function Page({ name }: { name: string }) {
  const [updated, setUpdated] = useState(false);
  draws[name] = (draws[name] ?? 0) + 1;
  update = () => setUpdated(true);
  return <p>{updated ? `${name}, mise à jour` : name}</p>;
}

describe('what a test renders ends with it', () => {
  it('a test ends with an update still queued', () => {
    render(<Page name="La première page" />);
    // Outside act, as a fetch or a timer would: React's real Scheduler holds it, and
    // this test is over before its turn comes.
    update();
    expect(screen.getByText('La première page')).toBeInTheDocument();
  });

  it('the page is gone for the next test, and its update never runs', async () => {
    expect(draws['La première page'], 'the test above must run first').toBe(1);
    expect(document.body).toBeEmptyDOMElement();

    // The same update on a second page, queued after the first one's. Once this one is
    // drawn, the first one's turn has come and gone.
    render(<Page name="La seconde page" />);
    update();
    expect(await screen.findByText('La seconde page, mise à jour')).toBeInTheDocument();
    expect(draws['La première page']).toBe(1);
  });
});
