import { type NextRequest, NextResponse } from 'next/server';
import { callApiPro, respondPro } from '../../../../../lib/bff-pro';
import { clearProSalonCookie, setProSalonCookie } from '../../../../../lib/session';

/// Pro BFF: switch the acting salon (module `access` R6). The selection is
/// VALIDATED against the backend BEFORE the httpOnly cookie is set — a
/// forged/revoked salon id never poisons the cookie (T55; the uniform 403
/// flows back). `{salonId: null}` clears the selection (back to the default
/// salon). A 200 returns the SELECTED salon's /me/provider payload so the
/// client reshapes without an extra probe.
export async function POST(req: NextRequest) {
  const { salonId } = await req.json().catch(() => ({}));

  if (salonId === null || salonId === undefined || salonId === '') {
    const res = NextResponse.json({ ok: true });
    clearProSalonCookie(res);
    return res;
  }
  if (typeof salonId !== 'string') {
    return NextResponse.json({ error: 'invalid_input' }, { status: 400 });
  }

  const probe = await callApiPro(
    req,
    `/me/provider?salonId=${encodeURIComponent(salonId)}`,
  );
  const res = respondPro(probe);
  if (probe.status === 200) setProSalonCookie(res, salonId);
  return res;
}
