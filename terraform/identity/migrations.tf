# One-time changes to the lab's existing state. Delete this file after the next apply of this root:
# in a new account the import fails, because there is no stream to import yet.

# A late log event made this stream after the vpn root was destroyed on 2026-12-23.
import {
  to = aws_cloudwatch_log_stream.vpn_connections["platform"]
  id = "/client-vpn/dev/platform:connections"
}

# Renamed only. The SAML provider itself does not change.
moved {
  from = aws_iam_saml_provider.this
  to   = aws_iam_saml_provider.audience_app
}
