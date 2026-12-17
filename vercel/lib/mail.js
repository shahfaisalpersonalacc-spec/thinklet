// Sends the 6-digit codes (verify email / reset password) through Brevo's
// transactional email API: https://developers.brevo.com/reference/send-transac-email
// Needs BREVO_API_KEY and MAIL_FROM (a sender verified in Brevo); MAIL_FROM_NAME
// is optional. Without a key, local development prints the code to the
// server console instead; on Vercel it's an error.
import { HttpError } from './http.js';

const SUBJECTS = {
  verify: 'Your Thinklet code',
  reset: 'Reset your Thinklet password',
};
const LINES = {
  verify: 'Enter this code in Thinklet to confirm your email:',
  reset: 'Enter this code in Thinklet to choose a new password:',
};

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);

function html(purpose, code) {
  return `<!doctype html><html><body style="margin:0;background:#FAF8FF;font-family:Arial,sans-serif;color:#2A2840">
<div style="max-width:440px;margin:0 auto;padding:32px 24px">
<p style="font-size:20px;font-weight:800;margin:0 0 16px">Thinklet</p>
<p style="font-size:15px;line-height:1.5;margin:0 0 16px">${esc(LINES[purpose])}</p>
<p style="font-size:34px;font-weight:800;letter-spacing:8px;margin:0 0 16px;color:#5A47D6">${esc(code)}</p>
<p style="font-size:13px;line-height:1.5;color:#6B6885;margin:0">It works for 15 minutes. If you didn't ask for it, you can ignore this email.</p>
</div></body></html>`;
}

let sender = brevoSend;

/** Tests swap the sender. */
export function setMailSender(fn) {
  sender = fn ?? brevoSend;
}

/** Emails [code] to [email]; purpose is 'verify' or 'reset'. */
export function sendCode(email, code, purpose) {
  return sender({ email, code, purpose });
}

async function brevoSend({ email, code, purpose }) {
  const key = process.env.BREVO_API_KEY;
  const from = process.env.MAIL_FROM;
  if (!key || !from) {
    if (!process.env.VERCEL) {
      console.log(`[mail] ${purpose} code for ${email}: ${code}  (no BREVO_API_KEY; local only)`);
      return;
    }
    throw new HttpError(500, "Email isn't set up on the server yet (BREVO_API_KEY / MAIL_FROM).");
  }
  let res;
  try {
    res = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: { accept: 'application/json', 'content-type': 'application/json', 'api-key': key },
      body: JSON.stringify({
        sender: { email: from, name: process.env.MAIL_FROM_NAME || 'Thinklet' },
        to: [{ email }],
        subject: SUBJECTS[purpose],
        htmlContent: html(purpose, code),
      }),
    });
  } catch (e) {
    console.error('brevo send failed', e);
    throw new HttpError(502, "Couldn't send the email. Try again in a minute.");
  }
  if (!res.ok) {
    console.error('brevo send failed', res.status, await res.text().catch(() => ''));
    throw new HttpError(502, "Couldn't send the email. Try again in a minute.");
  }
}
