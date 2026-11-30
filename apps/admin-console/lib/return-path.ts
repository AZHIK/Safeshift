/**
 * Where an action sends the person back to: the page they acted on, with its
 * filters, so they keep their place in the list. Only console paths on an
 * allow-list are accepted, so a form cannot redirect anywhere else.
 */
export function safeReturnPath(formData: FormData, allowed: string[], fallback: string): string {
  const requested = String(formData.get('return_to') ?? '');
  if (!requested.startsWith('/') || requested.startsWith('//') || requested.includes('\\')) {
    return fallback;
  }
  const [path] = requested.split(/[?#]/);
  return allowed.includes(path) ? requested.split('#')[0] : fallback;
}

/** Adds ok/error to a path that may already carry a query string. */
export function withMessage(
  path: string,
  kind: 'ok' | 'error',
  message: string,
  anchor?: string,
): string {
  const [pathname, query = ''] = path.split('?');
  // Keep the person's filters; drop any earlier message.
  const kept = query.split('&').filter((pair) => pair && !/^(ok|error)=/.test(pair));
  kept.push(`${kind}=${encodeURIComponent(message)}`);
  return `${pathname}?${kept.join('&')}${anchor ? `#${anchor}` : ''}`;
}
