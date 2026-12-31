# Adopt the committed dev-account DNS resources into the existing accounts state.
import {
  to = aws_route53_zone.roamie_development_dns
  id = "Z029289014MXBM429A9X7"
}

import {
  for_each = {
    "0" = "5db381ab8d920d8f48f40b1b950beb79/c3b80c967e21f09804ed536ba89c2788"
    "1" = "5db381ab8d920d8f48f40b1b950beb79/5b2f564edd1e16b9170f6e96ffd6628d"
    "2" = "5db381ab8d920d8f48f40b1b950beb79/9be2da38be9996552dd4be89f9423462"
    "3" = "5db381ab8d920d8f48f40b1b950beb79/417942fefee4ebe57eea30c65b384839"
  }
  to = cloudflare_dns_record.roamie_development_delegation[each.key]
  id = each.value
}
