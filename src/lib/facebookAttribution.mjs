// Preserve genuine external referral hosts. The exact campaign marker is a
// synthetic source bucket, not a DNS host or proof of a Facebook click.
export function facebookOrganicReferrer(search, referrerHost) {
  const query = new URLSearchParams(search)
  if (query.get('utm_source')?.toLowerCase() === 'facebook' &&
      query.get('utm_medium')?.toLowerCase() === 'social' &&
      query.get('utm_campaign')?.toLowerCase() === 'organic') {
    return 'utm.facebook.social.organic'
  }
  return referrerHost
}
