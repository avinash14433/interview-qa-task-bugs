#!/usr/bin/env bash
# Creates one GitHub issue per bug, plus one tracking issue that links them all.
# Requires: GitHub CLI (https://cli.github.com) -> run `gh auth login` once.
# Usage:  REPO=your-user/your-repo APP_URL=https://your-app-url ./create_issues.sh
set -euo pipefail

REPO="${REPO:?Set REPO=owner/repo}"
APP_URL="${APP_URL:-https://interview-qa-task.vercel.app}"
ENV_INFO="**Environment:** ${APP_URL} | Role: Admin | Browser: Chrome (latest) | OS: Windows 11 | Build: <version/commit>"
CREATED=()

# ---------- labels ----------
for l in "bug:d73a4a" "severity:critical:b60205" "severity:high:d93f0b" "severity:medium:fbca04" \
         "severity:low:0e8a16" "area:cart:1d76db" "area:listing:5319e7" "area:checkout:0052cc" \
         "area:auth:000000" "area:ui:c5def5" "security:b60205" "tracking:ededed"; do
  name="${l%:*}"; color="${l##*:}"
  gh label create "$name" --color "$color" --repo "$REPO" --force >/dev/null
done

issue() {
  local title="$1" labels="$2" body url
  body="$(cat)

---
${ENV_INFO}"
  url=$(gh issue create --repo "$REPO" --title "$title" --label "$labels" --body "$body")
  echo "Created: $url"
  CREATED+=("- [ ] ${url} — ${title}")
}

# =====================================================================
# CART AND PRICING
# =====================================================================

issue "[Cart] Line total ignores quantity (shows unit price only)" "bug,severity:critical,area:cart" <<'EOF'
**Bug ID:** `CART_QTY_IGNORED`

**Steps to reproduce**
1. Open the product listing and add any product to the cart.
2. Open the cart.
3. Change the quantity of that line item to 3.

**Expected:** Line total = unit price × 3.
**Actual:** Line total stays equal to the unit price; quantity is not applied. Cart subtotal and order total are understated.

**Impact:** Customer is undercharged; revenue loss on every multi-quantity order.
EOF

issue "[Cart] SAVE10 coupon applied twice (~19% off instead of 10%)" "bug,severity:critical,area:cart" <<'EOF'
**Bug ID:** `DISCOUNT_DOUBLE`

**Steps to reproduce**
1. Add products so the subtotal is ₹1,000.
2. In the cart, apply coupon `SAVE10`.
3. Check the discount and the discounted subtotal.

**Expected:** Discount = ₹100; discounted subtotal = ₹900.
**Actual:** Discount ≈ ₹190; discounted subtotal ≈ ₹810 (10% applied, then 10% again on the result).

**Impact:** Over-discounting on every coupon order.
EOF

issue "[Cart] Tax rounded per line item instead of on discounted total" "bug,severity:medium,area:cart" <<'EOF'
**Bug ID:** `TAX_ROUNDING`

**Steps to reproduce**
1. Add 3+ different products whose prices produce fractional tax per line (e.g. odd paise amounts).
2. Apply coupon `SAVE10`.
3. Compare the displayed tax with: round(discounted subtotal × tax rate).

**Expected:** Tax is calculated once on the discounted total, then rounded.
**Actual:** Tax is rounded on each line item and summed; the total tax is off by a few rupees.

**Impact:** Incorrect tax amount on invoices — compliance risk.
EOF

issue "[Cart] Can add more units than available stock" "bug,severity:high,area:cart" <<'EOF'
**Bug ID:** `STOCK_LIMIT_IGNORED`

**Steps to reproduce**
1. Open a product showing limited stock (e.g. "Only 5 left").
2. Add it to the cart and set quantity to 10 (or click Add to Cart repeatedly).

**Expected:** Quantity is capped at available stock with a message such as "Only 5 in stock".
**Actual:** Quantity above stock is accepted and can proceed to checkout.

**Impact:** Overselling; orders that cannot be fulfilled.
EOF

issue "[Cart] Removing a line item deletes a different item" "bug,severity:high,area:cart" <<'EOF'
**Bug ID:** `DELETE_WRONG_ITEM`

**Steps to reproduce**
1. Add 3 different products (A, B, C) to the cart.
2. Click Remove on product B.

**Expected:** Product B is removed; A and C remain.
**Actual:** A different product (e.g. A or C) is removed; B remains.

**Impact:** Customer may order items they removed.
EOF

issue "[Cart] Header cart badge count does not update" "bug,severity:medium,area:cart,area:ui" <<'EOF'
**Bug ID:** `CART_BADGE_STALE`

**Steps to reproduce**
1. Note the cart count in the header (e.g. 0).
2. Add a product to the cart.
3. Remove a product / change quantity.

**Expected:** Header badge updates immediately to the current item count.
**Actual:** Badge keeps the old count until a page refresh (or never updates).

EOF

issue "[Cart] Currency shown as \$ in cart but ₹ on listing" "bug,severity:medium,area:cart,area:ui" <<'EOF'
**Bug ID:** `CURRENCY_INCONSISTENT`

**Steps to reproduce**
1. On the product listing, note a product price (shown in ₹).
2. Add it to the cart and open the cart.

**Expected:** Cart shows prices in ₹, same as listing.
**Actual:** Cart shows prices with `$`.

**Impact:** Customer confusion about the amount charged.
EOF

issue "[Cart] Quantity field accepts 0, negative and decimal values" "bug,severity:high,area:cart" <<'EOF'
**Bug ID:** `QTY_ALLOWS_INVALID`

**Steps to reproduce**
1. Add a product to the cart.
2. Enter each in the quantity field: `0`, `-2`, `1.5`.

**Expected:** Only whole numbers ≥ 1 accepted; invalid input rejected with a message.
**Actual:** All values are accepted; negative quantity can reduce the cart total.

**Impact:** Negative/fractional totals; possible price manipulation.
EOF

# =====================================================================
# PRODUCT LISTING
# =====================================================================

issue "[Listing] Search is case-sensitive" "bug,severity:medium,area:listing" <<'EOF'
**Bug ID:** `SEARCH_CASE_SENSITIVE`

**Steps to reproduce**
1. Open the product listing.
2. Search `Kadai` → results shown.
3. Search `kadai` (lowercase).

**Expected:** Both searches return the same results.
**Actual:** `kadai` returns no results.

EOF

issue "[Listing] Changing sort resets category filter to \"All\"" "bug,severity:medium,area:listing" <<'EOF'
**Bug ID:** `FILTER_RESET_ON_SORT`

**Steps to reproduce**
1. Open the product listing.
2. Select a category filter (e.g. Cookware).
3. Change sort (e.g. Price: Low to High).

**Expected:** Category filter stays selected; filtered results are re-sorted.
**Actual:** Category filter resets to "All"; all products are shown.

EOF

issue "[Listing] Pagination repeats last item of previous page" "bug,severity:medium,area:listing" <<'EOF'
**Bug ID:** `PAGINATION_DUPLICATE`

**Steps to reproduce**
1. Open the product listing (enough products for 2+ pages).
2. Note the last product on page 1.
3. Go to page 2.

**Expected:** Page 2 starts with the next product; no duplicates.
**Actual:** Page 2 (and every later page) starts with the last product of the previous page.

**Root cause hint:** page offset is off by one.
EOF

issue "[Listing] Endless \"Loading products\" spinner when no results" "bug,severity:medium,area:listing" <<'EOF'
**Bug ID:** `SPINNER_NEVER_STOPS`

**Steps to reproduce**
1. Open the product listing.
2. Search for a term that matches nothing (e.g. `zzzz`), or pick a filter with no products.

**Expected:** Spinner stops; empty-state message shown (e.g. "No products found").
**Actual:** "Loading products" spinner shows indefinitely.

EOF

# =====================================================================
# FORMS AND CHECKOUT
# =====================================================================

issue "[Checkout] Email validation accepts invalid emails" "bug,severity:medium,area:checkout" <<'EOF'
**Bug ID:** `EMAIL_VALIDATION_WEAK`

**Steps to reproduce**
1. Go to checkout.
2. Enter each in Email: `abc`, `abc@`, `abc@com`, `a@b`.
3. Submit.

**Expected:** Invalid formats rejected with an error message.
**Actual:** Invalid emails are accepted.

EOF

issue "[Checkout] Phone field accepts letters" "bug,severity:medium,area:checkout" <<'EOF'
**Bug ID:** `PHONE_ACCEPTS_LETTERS`

**Steps to reproduce**
1. Go to checkout.
2. Enter `98abc12345` in Phone.
3. Submit.

**Expected:** Only digits accepted (10-digit Indian mobile number); error shown otherwise.
**Actual:** Letters accepted and form submits.

EOF

issue "[Checkout] Pincode has no validation" "bug,severity:medium,area:checkout" <<'EOF'
**Bug ID:** `PINCODE_NO_VALIDATION`

**Steps to reproduce**
1. Go to checkout.
2. Enter each in Pincode: `12`, `abcdef`, `1234567`.
3. Submit.

**Expected:** Only a 6-digit numeric pincode accepted.
**Actual:** Any value is accepted.

EOF

issue "[Checkout] Whitespace-only input passes required fields" "bug,severity:medium,area:checkout" <<'EOF'
**Bug ID:** `WHITESPACE_PASSES_REQUIRED`

**Steps to reproduce**
1. Go to checkout.
2. Enter only spaces in required fields (Name, Address).
3. Submit.

**Expected:** Input is trimmed; "This field is required" shown.
**Actual:** Form submits with blank values.

EOF

issue "[Checkout] Name field has no maximum length" "bug,severity:low,area:checkout" <<'EOF'
**Bug ID:** `NAME_NO_MAX_LENGTH`

**Steps to reproduce**
1. Go to checkout.
2. Paste a 1,000+ character string into Name.
3. Submit.

**Expected:** Input limited (e.g. 100 chars) with a message.
**Actual:** Any length accepted; layout may break on order summary.

EOF

issue "[Checkout] Pressing Enter does not submit the form" "bug,severity:low,area:checkout" <<'EOF'
**Bug ID:** `ENTER_DOES_NOT_SUBMIT`

**Steps to reproduce**
1. Go to checkout and fill all fields with valid data.
2. With focus in any input, press Enter.

**Expected:** Form submits (standard form behaviour / accessibility).
**Actual:** Nothing happens; only clicking the button submits.
EOF

issue "[Checkout] Double-clicking Place Order creates two orders" "bug,severity:critical,area:checkout" <<'EOF'
**Bug ID:** `DOUBLE_SUBMIT`

**Steps to reproduce**
1. Go to checkout and fill valid data.
2. Double-click Place Order quickly.
3. Check orders (admin / order history / network tab).

**Expected:** Button disabled after first click; one order created.
**Actual:** Two order requests sent; duplicate orders created.

**Impact:** Duplicate charges to the customer.
EOF

issue "[Checkout] Success toast shown when order fails" "bug,severity:high,area:checkout" <<'EOF'
**Bug ID:** `TOAST_ON_FAILURE`

**Steps to reproduce**
1. Go to checkout and fill valid data.
2. Force a failure (DevTools → Network → Offline, or block the order API request).
3. Click Place Order.

**Expected:** Error toast/message; order not confirmed.
**Actual:** Success toast shown although the order failed.

**Impact:** Customer believes the order was placed.
EOF

# =====================================================================
# AUTH AND SECURITY
# =====================================================================

issue "[Auth] Logout does not end the session" "bug,severity:critical,area:auth,security" <<'EOF'
**Bug ID:** `LOGOUT_LEAVES_ACCOUNT`

**Steps to reproduce**
1. Log in as Admin.
2. Click Logout.
3. Press browser Back, or open an account page URL directly.

**Expected:** Session/token cleared; user redirected to login.
**Actual:** Account pages still accessible; user still appears logged in.

**Impact:** Account takeover risk on shared devices.
EOF

issue "[Auth] Admin route accessible without login or admin role" "bug,severity:critical,area:auth,security" <<'EOF'
**Bug ID:** `ADMIN_ROUTE_UNGUARDED`

**Steps to reproduce**
1. Log in as Admin and note the admin page URL (`https://interview-qa-task.vercel.app/admin`).
2. Log out (or open an incognito window).
3. Open `https://interview-qa-task.vercel.app/admin` directly.

**Expected:** Redirect to login / 403 Forbidden.
**Actual:** Admin page loads without logging in.

**Impact:** Unauthorised access to admin functions.
EOF

issue "[Security] Stored XSS in product reviews" "bug,severity:critical,area:listing,security" <<'EOF'
**Bug ID:** `XSS_REVIEW`

**Steps to reproduce**
1. Open any product and go to Reviews.
2. Submit a review with the text: `<img src=x onerror=alert('XSS')>`
3. Reload the product page.

**Expected:** Review text is escaped and shown as plain text.
**Actual:** Script executes (alert box appears) for every visitor.

**Impact:** Session/cookie theft, defacement for all users viewing the product.
EOF

# =====================================================================
# UI
# =====================================================================

issue "[UI] Spelling mistakes in UI copy" "bug,severity:low,area:ui" <<'EOF'
**Bug ID:** `COPY_TYPOS`

**Steps to reproduce**
1. Browse listing, cart and checkout pages.

**Expected:** Text is spelled correctly.
**Actual:** Typos found:

| Page | Current text | Should be |
|---|---|---|
| <page> | <typo> | <correct> |

EOF

issue "[UI] Modal close button is off-screen" "bug,severity:medium,area:ui" <<'EOF'
**Bug ID:** `MODAL_CLOSE_OFFSCREEN`

**Steps to reproduce**
1. Open <modal name, e.g. product quick view>.
2. Look for the close (×) button; try on a 1366×768 screen and a mobile viewport.

**Expected:** Close button visible inside the viewport.
**Actual:** Close button is positioned outside the visible area; user cannot close the modal (except by Esc/refresh).

EOF

# =====================================================================
# TRACKING ISSUE (links all of the above)
# =====================================================================
TRACK_BODY="Tracking issue for all defects found during exploratory testing.

**Total:** ${#CREATED[@]} bugs

$(printf '%s\n' "${CREATED[@]}")

---
${ENV_INFO}"
gh issue create --repo "$REPO" --title "[Tracking] Test cycle defects — ${#CREATED[@]} bugs" \
  --label "tracking" --body "$TRACK_BODY"
echo "Done."
