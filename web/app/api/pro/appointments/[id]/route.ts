import type { NextRequest } from 'next/server';
import { callApiPro, respondPro } from '../../../../../lib/bff-pro';

/// Pro BFF: one of the salon's bookings, with the number its client gave
/// (decision 297 — docs/design/client-phone-for-salon.md §3.1). The server
/// resolves the caller's access in the booking's own salon (→ 403). A client's
/// number is on it, so no cache may keep it, as the API's own answer says.
export async function GET(
  req: NextRequest,
  { params }: { params: { id: string } },
) {
  const res = respondPro(
    await callApiPro(req, `/appointments/${encodeURIComponent(params.id)}`),
  );
  res.headers.set('Cache-Control', 'private, no-store');
  return res;
}
