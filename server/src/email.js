// Each email company is one function: send({ to, subject, text }).
// To change companies, write another function like this one.
export function resendSender(apiKey, from, fetcher = fetch) {
  return async ({ to, subject, text }) => {
    const response = await fetcher('https://api.resend.com/emails', {
      method: 'POST',
      headers: { authorization: `Bearer ${apiKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({ from, to: [to], subject, text }),
      signal: AbortSignal.timeout(15_000),
    });
    // Never include the message in the error: it holds the code.
    if (!response.ok) throw new Error(`Email company answered ${response.status}`);
  };
}
