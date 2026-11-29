#!/usr/bin/env bash
# Kettleworks (https://interview-qa-task.vercel.app) — Customer-role defects
# Creates one detailed GitHub issue per bug + a tracking issue.
# Re-run safe: if an issue with the same title exists, its body is UPDATED instead of duplicated.
set -euo pipefail

REPO="${REPO:?Set REPO=owner/repo}"
APP="https://interview-qa-task.vercel.app"
ENV_BLOCK="### Environment
| Field | Value |
|---|---|
| Application | Kettleworks — ${APP} |
| Role | Customer (also checked signed-out where stated) |
| Browser | Chrome (latest), Windows 11 |
| Test type | Manual, exploratory |
| Reproducibility | Always (100%) |"

declare -A TRACK   # module -> list lines
TOTAL=0

for l in "bug:d73a4a" "role:customer:0e8a16" "severity:critical:b60205" "severity:high:d93f0b" \
         "severity:medium:fbca04" "severity:low:c2e0c6" "priority:P1:b60205" "priority:P2:d93f0b" \
         "priority:P3:fbca04" "area:auth:000000" "area:product:5319e7" "area:cart:1d76db" \
         "area:checkout:0052cc" "area:listing:7057ff" "area:ui:c5def5" "security:b60205" "tracking:ededed"; do
  gh label create "${l%:*}" --color "${l##*:}" --repo "$REPO" --force >/dev/null
done

ALL="$(gh issue list --repo "$REPO" --state all --limit 1000 --json number,title,url)"

# issue "<module>" "<title>" "<severity>" "<priority>" "<extra labels>"  <<'EOF' body EOF
issue() {
  local module="$1" title="[Customer] $2" sev="$3" pri="$4" extra="$5" body url
  body="$(cat)

${ENV_BLOCK}"
  url=$(jq -r --arg t "$title" '.[] | select(.title==$t) | .url' <<<"$ALL" | head -1)
  if [[ -n "$url" ]]; then
    gh issue edit "$url" --body "$body" --add-label "bug,role:customer,severity:$sev,priority:$pri${extra:+,$extra}" >/dev/null
    echo "Updated: $url"
  else
    url=$(gh issue create --repo "$REPO" --title "$title" --body "$body" \
          --label "bug,role:customer,severity:$sev,priority:$pri${extra:+,$extra}")
    echo "Created: $url"
  fi
  TRACK[$module]+="- [ ] ${url} — \`${sev}\` ${2}"$'\n'
  TOTAL=$((TOTAL+1))
}

# =====================================================================
# 1. ACCESS AND ACCOUNT
# =====================================================================

issue "Access and account" "[Auth] /admin is open to customers and signed-out visitors" critical P1 "area:auth,security" <<'EOF'
**Bug ID:** `C01_ADMIN_ROUTE_OPEN` · **Module:** Access control · **Route:** `/admin`

### Summary
The admin page ("Shop tools") has no route guard. Any signed-in customer, and even a signed-out visitor, can open it and see the full stock list and total stock value.

### Preconditions
- A Customer account (any email/password).
- One incognito window with no session.

### Steps to reproduce
1. Open `https://interview-qa-task.vercel.app/login` and sign in as a Customer.
2. Type `https://interview-qa-task.vercel.app/admin` in the address bar and press Enter.
3. Observe the page.
4. Open an incognito window (not signed in) and open the same `/admin` URL.

### Expected result
- Customer: "Access denied" (403) or redirect to Shop.
- Signed-out visitor: redirect to `/login`.
- Admin data is never rendered for non-admin roles.

### Actual result
- "Shop tools" page loads for both the Customer and the signed-out visitor.
- Full stock list and stock value are visible.
- The admin guard appears to be switched off.

### Impact
Confidential business data (inventory, stock value) is exposed to the public. Any admin actions on this page are available to anyone.

### Suggested fix
Re-enable the route guard: check the authenticated user's role (`role === 'admin'`) before rendering `/admin`, and enforce the same check on the server/API, not only in the UI.
EOF

issue "Access and account" "[Auth] Login accepts any email and any password" critical P1 "area:auth,security" <<'EOF'
**Bug ID:** `C02_LOGIN_NO_AUTH` · **Module:** Login · **Route:** `/login`

### Summary
The Sign in page signs the user in with any input. There is no email-format validation and no credential check.

### Test data
| Email | Password |
|---|---|
| `abc` | `1` |
| `test@` | `wrong` |
| (any registered-looking email) | (any wrong password) |

### Steps to reproduce
1. Open `/login`.
2. Enter Email `abc` and Password `1`.
3. Click **Sign in**.
4. Repeat with the other rows of test data.

### Expected result
- Invalid email format → inline error "Enter a valid email address".
- Wrong credentials → "Incorrect email or password"; user stays signed out.

### Actual result
Every combination signs in successfully and the header shows the user as signed in.

### Impact
No real authentication: anyone can sign in as any user, which combined with C01/C04 exposes admin and personal data.

### Suggested fix
Validate email format on the client and server; authenticate against stored credentials and only create a session on success.
EOF

issue "Access and account" "[Auth] Logout does not clear account details" critical P1 "area:auth,security" <<'EOF'
**Bug ID:** `C03_LOGOUT_KEEPS_ACCOUNT` · **Module:** Logout / Account · **Route:** `/account`

### Summary
After signing out, the Account page still shows the previous user's name, email and role.

### Steps to reproduce
1. Sign in as a Customer (e.g. `customer1@test.com`).
2. Open `/account` — note the name, email and role.
3. Sign out from the header.
4. Open `/account` again (or press browser Back).

### Expected result
Redirect to `/login`. No user details visible after logout.

### Actual result
`/account` still displays the previous user's name, email and role.

### Impact
On a shared device the next person sees the previous customer's personal details.

### Suggested fix
On logout, clear the session/token and all stored user data (local storage/state); guard `/account` so it requires an active session.
EOF

issue "Access and account" "[Auth] Previous customer's orders and addresses visible to next user" critical P1 "area:auth,security" <<'EOF'
**Bug ID:** `C04_ORDERS_SHARED` · **Module:** Orders / Session · **Route:** `/orders`

### Summary
Logout empties the cart but not the orders. The next person who signs in on the same browser sees the previous customer's orders, including delivery addresses.

### Preconditions
Same browser for both users.

### Steps to reproduce
1. Sign in as Customer A (`customerA@test.com`).
2. Add a product to the cart and place an order with address "Flat 1, Street A, Hyderabad".
3. Sign out.
4. Sign in as Customer B (`customerB@test.com`).
5. Open **Orders** (`/orders`).

### Expected result
Customer B sees only their own orders (none in this case).

### Actual result
Customer B sees Customer A's order and the full delivery address.

### Impact
Personal data leak (names, addresses, order history) between users — privacy/compliance risk.

### Suggested fix
Store orders per user ID; clear order state on logout; filter `/orders` by the signed-in user on the server.
EOF

issue "Access and account" "[Auth] /orders and /order/<id> accessible without login" critical P1 "area:auth,security" <<'EOF'
**Bug ID:** `C05_ORDERS_NO_LOGIN` · **Module:** Orders · **Routes:** `/orders`, `/order/<id>`

### Summary
Guests can open the Orders list and individual order pages without signing in.

### Preconditions
At least one order already placed on this browser (or a known order ID).

### Steps to reproduce
1. Sign out (or open an incognito window).
2. Click **Orders** in the header, or open `/orders`.
3. Open an order link, or `/order/<id>` directly.

### Expected result
Redirect to `/login` for both routes.

### Actual result
Orders list and order details (items, address, totals) load for a guest.

### Impact
Order and address data available to anyone with the URL.

### Suggested fix
Add an auth guard to `/orders` and `/order/:id`; verify on the server that the order belongs to the requesting user.
EOF

# =====================================================================
# 2. PRODUCT PAGE
# =====================================================================

issue "Product page" "[Product] Quantity accepts 0, negatives, decimals, letters and 999" high P1 "area:product" <<'EOF'
**Bug ID:** `C06_QTY_INVALID` · **Module:** Product page – Quantity

### Summary
The quantity input accepts any value. A negative quantity is added to the cart and reduces the cart total.

### Test data
| Input | Expected | Actual |
|---|---|---|
| `0` | Rejected | Accepted |
| `-2` | Rejected | Accepted, cart total decreases |
| `1.5` | Rejected | Accepted |
| `abc` | Rejected | Accepted |
| `999` | Capped at stock | Accepted |

### Steps to reproduce
1. Open any product page from Shop.
2. Enter each value from the table in **Quantity**.
3. Click **Add to cart** after each.
4. Open **Cart** and check the line items and total.

### Expected result
Only whole numbers from 1 to the available stock are accepted; otherwise an inline error is shown and Add to cart is disabled.

### Actual result
All inputs are accepted. `-2` creates a negative line and lowers the cart total.

### Impact
Customers can reduce what they pay; cart totals become invalid.

### Suggested fix
Use `type="number" min="1" max="<stock>" step="1"` plus JS/server validation (integer, 1 ≤ qty ≤ stock).
EOF

issue "Product page" "[Product] Can add more units than the stock shown" high P2 "area:product" <<'EOF'
**Bug ID:** `C07_STOCK_IGNORED` · **Module:** Product page – Stock

### Summary
The stock count shown on the product page is not enforced.

### Test data
Product with **3 in stock**; quantity **10**.

### Steps to reproduce
1. Open a product showing "3 in stock".
2. Set Quantity to `10`.
3. Click **Add to cart**.
4. Open Cart.

### Expected result
Quantity limited to 3 with a message "Only 3 in stock".

### Actual result
10 units are added to the cart and can be checked out.

### Impact
Overselling; orders that cannot be fulfilled.

### Suggested fix
Validate quantity against stock on Add to cart and again at checkout (server-side).
EOF

issue "Product page" "[Product] Cart badge only counts up, never down" medium P2 "area:cart,area:ui" <<'EOF'
**Bug ID:** `C08_BADGE_STALE` · **Module:** Header – Cart badge

### Summary
The cart count in the header increases on Add to cart but does not decrease when items are removed or quantity is lowered.

### Steps to reproduce
1. Start with an empty cart (header shows Cart 0).
2. Add product A (qty 1) and product B (qty 1) → badge shows 2.
3. Open Cart and remove product B.
4. Change product A quantity from 2 to 1 (if editable).
5. Check the header badge.

### Expected result
Badge shows the current item count (1).

### Actual result
Badge still shows 2 (the highest count reached).

### Impact
Misleading cart state; customer may think items are still in the cart.

### Suggested fix
Derive the badge from the cart state on every change (add, remove, quantity update) instead of incrementing a counter.
EOF

issue "Product page" "[Security] Stored XSS in product reviews" critical P1 "area:product,security" <<'EOF'
**Bug ID:** `C09_REVIEW_XSS` · **Module:** Product page – Reviews

### Summary
Review text is rendered as raw HTML, so a script in a review runs for every visitor who opens the product.

### Test data
```
<img src=x onerror=alert(1)>
```

### Steps to reproduce
1. Open any product page.
2. In the Reviews section, enter the payload above as the review text.
3. Submit the review.
4. Reload the product page (or open it in another browser).

### Expected result
The review shows the text literally (`<img src=x onerror=alert(1)>`); no script runs.

### Actual result
An `alert(1)` dialog appears on every page load — the HTML is executed.

### Impact
Stored XSS: an attacker can steal sessions, redirect users or deface the page for all visitors.

### Suggested fix
Render review text as plain text (no `innerHTML` / `dangerouslySetInnerHTML`); sanitise input on the server.
EOF

issue "Product page" "[Product] Every review shows 'Verified buyer', including guests" medium P2 "area:product" <<'EOF'
**Bug ID:** `C10_FAKE_VERIFIED` · **Module:** Product page – Reviews

### Summary
All reviews carry a "Verified buyer" badge, even reviews from signed-out users who never bought the product.

### Steps to reproduce
1. Sign out.
2. Open a product you have never ordered.
3. Submit a review.
4. Look at the badge on your review.

### Expected result
"Verified buyer" only appears for signed-in users with a completed order containing that product.

### Actual result
The guest review shows "Verified buyer".

### Impact
Misleading to customers; undermines trust in reviews.

### Suggested fix
Set the badge from order history on the server; do not hard-code it.
EOF

issue "Product page" "[Product] Care and sizing guide modal cannot be closed" medium P2 "area:product,area:ui" <<'EOF'
**Bug ID:** `C11_MODAL_NO_CLOSE` · **Module:** Product page – Care and sizing guide

### Summary
The Close button of the "Care and sizing guide" modal is positioned off-screen, and pressing Esc does not close it. The user is stuck until they reload.

### Steps to reproduce
1. Open any product page.
2. Click **Care and sizing guide**.
3. Look for the Close (×) button; scroll if needed.
4. Press **Esc**.
5. Click outside the modal.

### Expected result
Close button visible within the viewport; Esc and outside-click close the modal.

### Actual result
Close button is outside the visible area; Esc does nothing.

### Impact
User cannot continue shopping without refreshing; accessibility failure (keyboard users trapped).

### Suggested fix
Position the close button inside the modal container; add an Esc key handler and focus trap per WAI-ARIA dialog guidelines.
EOF

issue "Product page" "[Product] Typo in toast: 'Added to cart sucessfully'" low P3 "area:product,area:ui" <<'EOF'
**Bug ID:** `C12_TYPO_ADDED` · **Module:** Product page – Toast message

### Steps to reproduce
1. Open any product page.
2. Click **Add to cart**.
3. Read the toast message.

### Expected result
"Added to cart successfully"

### Actual result
"Added to cart **sucessfully**"

### Suggested fix
Correct the string; run a spell-check over UI copy.
EOF

# =====================================================================
# 3. CART
# =====================================================================

issue "Cart" "[Cart] Line total ignores quantity" critical P1 "area:cart" <<'EOF'
**Bug ID:** `C13_LINE_TOTAL_QTY` · **Module:** Cart – Line total · **Route:** `/cart`

### Summary
The line total equals the unit price regardless of quantity, so 2 items cost the same as 1.

### Test data
Any product, unit price **₹P**, quantity **2**.

### Steps to reproduce
1. Open a product, set Quantity to `2`, click **Add to cart**.
2. Open **Cart**.
3. Compare the line total with unit price × 2.

### Expected result
Line total = ₹P × 2; subtotal updated accordingly.

### Actual result
Line total = ₹P (quantity ignored).

### Impact
Cart under-reports the amount; see also C14 (checkout charges the correct, higher amount).

### Suggested fix
Compute line total as `unitPrice * quantity`, using the same function as checkout.
EOF

issue "Cart" "[Cart] Cart total does not match checkout total" critical P1 "area:cart,area:checkout" <<'EOF'
**Bug ID:** `C14_CART_CHECKOUT_MISMATCH` · **Module:** Cart vs Checkout · **Routes:** `/cart`, checkout

### Summary
The cart ignores quantity but checkout multiplies by it, so the customer sees one total in the cart and a different (higher) total at checkout.

### Steps to reproduce
1. Add a product with quantity `2`.
2. Open Cart and note the total.
3. Click **Checkout** and note the order total.

### Expected result
Identical subtotal, discount, GST, delivery and total on both pages.

### Actual result
Cart total ≈ 1 × price; checkout total ≈ 2 × price.

### Impact
Customer is charged more than the cart showed — trust and legal risk.

### Suggested fix
Use one shared pricing function for cart and checkout; add an automated test comparing both totals.
EOF

issue "Cart" "[Cart] Currency shows dollar sign in cart, rupee everywhere else" medium P2 "area:cart,area:ui" <<'EOF'
**Bug ID:** `C15_CURRENCY` · **Module:** Cart – Currency

### Summary
Prices on Shop, product and checkout pages use ₹, but the Cart page shows `$`.

### Steps to reproduce
1. On Shop, note a product price (e.g. ₹1,299).
2. Add it to the cart.
3. Open **Cart**.

### Expected result
Cart shows ₹1,299.

### Actual result
Cart shows $1,299.

### Impact
Customer confusion about the amount and currency being charged.

### Suggested fix
Use one shared currency formatter (`Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR' })`) across all pages.
EOF

issue "Cart" "[Cart] SAVE10 coupon gives ~19% off instead of 10%" critical P1 "area:cart" <<'EOF'
**Bug ID:** `C16_DISCOUNT_DOUBLE` · **Module:** Cart – Promo code

### Summary
The 10% coupon is applied twice (10% of the subtotal, then 10% again), giving about 19% off.

### Test data
Subtotal **₹1,000**, code **SAVE10**.

### Steps to reproduce
1. Add products until the subtotal is ₹1,000.
2. Enter `SAVE10` in the promo field and apply.
3. Check the discount and discounted subtotal.

### Expected result
Discount ₹100; discounted subtotal ₹900.

### Actual result
Discount ≈ ₹190; discounted subtotal ≈ ₹810.

### Impact
Revenue loss on every coupon order.

### Suggested fix
Apply the discount once: `discount = subtotal * 0.10`; ensure it is not re-applied on re-render.
EOF

issue "Cart" "[Cart] GST rounded per line instead of on discounted total" medium P2 "area:cart" <<'EOF'
**Bug ID:** `C17_GST_ROUNDING` · **Module:** Cart – Tax (GST)

### Summary
GST is calculated and rounded on each line item and then summed, instead of being calculated once on the discounted total. The result is off by a few rupees.

### Steps to reproduce
1. Add 3 or more different products to the cart.
2. Apply `SAVE10`.
3. Note the GST shown.
4. Calculate manually: round(discounted subtotal × GST rate).

### Expected result
GST = rounded value of (discounted subtotal × GST rate).

### Actual result
Displayed GST differs from the manual calculation by ₹1–₹3.

### Impact
Incorrect tax on the order/invoice — compliance risk.

### Suggested fix
Apply discount first, compute GST on the discounted total, round once at the end.
EOF

issue "Cart" "[Cart] Remove deletes the item above the one clicked" high P1 "area:cart" <<'EOF'
**Bug ID:** `C18_REMOVE_WRONG_ITEM` · **Module:** Cart – Remove item

### Summary
Clicking Remove on a cart row deletes the row before it. Only the first row removes correctly.

### Test data
Cart rows: **A** (row 1), **B** (row 2), **C** (row 3).

### Steps to reproduce
1. Add three different products A, B, C.
2. Open Cart.
3. Click **Remove** on row 3 (C).
4. Click **Remove** on row 1 (A) to compare.

### Expected result
Step 3 removes C; step 4 removes A.

### Actual result
Step 3 removes B (the row above); step 4 removes A correctly.

### Impact
Customer may check out items they removed and lose items they wanted.

### Suggested fix
Remove by item ID instead of index (likely an `index - 1` off-by-one).
EOF

issue "Cart" "[Cart] Promo discount stays applied after cart changes" high P2 "area:cart" <<'EOF'
**Bug ID:** `C19_PROMO_STALE` · **Module:** Cart – Promo code

### Summary
Once SAVE10 is applied, the discount amount is not recalculated when the cart changes.

### Steps to reproduce
1. Add products worth ₹2,000 and apply `SAVE10` (discount shown).
2. Remove products so the subtotal becomes ₹500.
3. Check the discount amount.

### Expected result
Discount recalculated on the new subtotal (₹50), or removed if the cart no longer qualifies.

### Actual result
The old discount stays applied and can exceed the new subtotal's 10%.

### Impact
Incorrect totals; discount larger than intended.

### Suggested fix
Recalculate promo on every cart change; revalidate the code at checkout.
EOF

# =====================================================================
# 4. CHECKOUT
# =====================================================================

issue "Checkout" "[Checkout] Weak email validation: a@b is accepted" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C20_EMAIL_WEAK` · **Module:** Checkout – Email field

### Test data
`a@b`, `abc@`, `abc@com`

### Steps to reproduce
1. Add a product and go to Checkout.
2. Fill all fields with valid data except Email.
3. Enter each test value in Email and click **Place order**.

### Expected result
Error "Enter a valid email address" for each value.

### Actual result
`a@b` passes validation.

### Suggested fix
Require a domain with a TLD (e.g. `^[^\s@]+@[^\s@]+\.[^\s@]{2,}$`) and validate on the server.
EOF

issue "Checkout" "[Checkout] Phone accepts letters and has no length limit" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C21_PHONE_INVALID` · **Module:** Checkout – Phone field

### Test data
`98abc12345`, `123`, `98765432109876543210`

### Steps to reproduce
1. Go to Checkout and fill valid data except Phone.
2. Enter each test value and click **Place order**.

### Expected result
Only a 10-digit Indian mobile number (starting 6–9) is accepted.

### Actual result
All values, including letters and 20 digits, are accepted.

### Suggested fix
Pattern `^[6-9]\d{9}$`, `inputmode="numeric"`, `maxlength="10"`.
EOF

issue "Checkout" "[Checkout] PIN code accepts any value" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C22_PIN_INVALID` · **Module:** Checkout – PIN code field

### Test data
`12`, `abcdef`, `1234567`, `000000`

### Steps to reproduce
1. Go to Checkout and fill valid data except PIN code.
2. Enter each test value and click **Place order**.

### Expected result
Only a 6-digit Indian PIN code (not starting with 0) is accepted.

### Actual result
All values accepted.

### Suggested fix
Pattern `^[1-9]\d{5}$`, `maxlength="6"`.
EOF

issue "Checkout" "[Checkout] Spaces-only values pass required fields" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C23_WHITESPACE_REQUIRED` · **Module:** Checkout – Required fields

### Steps to reproduce
1. Go to Checkout.
2. Enter only spaces (`   `) in Name and Address; fill the rest validly.
3. Click **Place order**.

### Expected result
"This field is required" on Name and Address.

### Actual result
Validation passes with blank values; order can be placed without a name or address.

### Suggested fix
Trim input before the required check, on client and server.
EOF

issue "Checkout" "[Checkout] Name field has no maximum length" low P3 "area:checkout" <<'EOF'
**Bug ID:** `C24_NAME_NO_MAX` · **Module:** Checkout – Name field

### Test data
A 1,000-character string (e.g. `A` × 1000).

### Steps to reproduce
1. Go to Checkout.
2. Paste the 1,000-character string in Name; fill the rest validly.
3. Place the order and view the confirmation / Orders page.

### Expected result
Input limited (e.g. 100 characters) with a message.

### Actual result
Full string accepted; layout of confirmation/orders may overflow.

### Suggested fix
Add `maxlength` and a server-side length check.
EOF

issue "Checkout" "[Checkout] Pressing Enter does not submit the form" low P3 "area:checkout" <<'EOF'
**Bug ID:** `C25_ENTER_NO_SUBMIT` · **Module:** Checkout – Keyboard

### Steps to reproduce
1. Go to Checkout and fill all fields validly.
2. Place the cursor in any field and press **Enter**.

### Expected result
Form submits (standard HTML form behaviour; needed for keyboard users).

### Actual result
Nothing happens; only a mouse click on Place order works.

### Suggested fix
Wrap fields in a `<form>` with `onSubmit`, and make Place order `type="submit"`.
EOF

issue "Checkout" "[Checkout] Double click on Place order creates two orders" critical P1 "area:checkout" <<'EOF'
**Bug ID:** `C26_DOUBLE_SUBMIT` · **Module:** Checkout – Place order

### Steps to reproduce
1. Add a product and go to Checkout; fill valid data.
2. Double-click **Place order** quickly.
3. Open **Orders**.

### Expected result
One order is created; the button is disabled/shows a loader after the first click.

### Actual result
Two identical orders are created.

### Impact
Duplicate orders and duplicate charges in a real payment flow.

### Suggested fix
Disable the button while submitting; use an idempotency key on the order request.
EOF

issue "Checkout" "[Checkout] Invalid form shows 'Order placed sucessfully'" high P1 "area:checkout" <<'EOF'
**Bug ID:** `C27_SUCCESS_ON_INVALID` · **Module:** Checkout – Feedback

### Steps to reproduce
1. Go to Checkout.
2. Leave Name empty and enter Phone `abc`.
3. Click **Place order**.

### Expected result
Only validation errors are shown; no success message; no order created.

### Actual result
Validation errors are displayed **and** a toast "Order placed sucessfully" appears at the same time.

### Impact
Customer believes the order was placed when it was not.

### Suggested fix
Show the success toast only after a successful order response.
EOF

issue "Checkout" "[Checkout] Typos: 'adress' and 'sucessfully'" low P3 "area:checkout,area:ui" <<'EOF'
**Bug ID:** `C28_CHECKOUT_TYPOS` · **Module:** Checkout and Confirmation – Copy

### Steps to reproduce
1. Open Checkout and read the labels.
2. Place an order and read the confirmation page.

### Expected vs actual
| Page | Actual | Expected |
|---|---|---|
| Checkout | adress | address |
| Checkout / Confirmation | sucessfully | successfully |

### Suggested fix
Correct the strings; add spell-check to the content review.
EOF

issue "Checkout" "[Checkout] Payment label 'Card on delivery' is unclear" low P3 "area:checkout,area:ui" <<'EOF'
**Bug ID:** `C29_PAYMENT_LABEL` · **Module:** Checkout – Payment options

### Steps to reproduce
1. Go to Checkout and view the payment method options.

### Expected result
Clear, standard labels, e.g. "Card" / "Cash on delivery".

### Actual result
Option is labelled "Card on delivery", which is not a standard method and is ambiguous.

### Note
Needs product confirmation of the intended label; likely meant to be "Card".
EOF

issue "Checkout" "[Checkout] Confirmation says 'Paid' though no payment is taken" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C30_PAID_MISLEADING` · **Module:** Order confirmation

### Steps to reproduce
1. Place an order.
2. Read the order status and message on the confirmation page.
3. Read the site footer.

### Expected result
Messages consistent with the footer ("No orders are dispatched and no payment is taken"), e.g. status "Placed", no receipt promise.

### Actual result
Confirmation shows status **"Paid"** and "A receipt is on its way", contradicting the footer.

### Impact
Misleading payment status.

### Suggested fix
Show the real payment status; remove the receipt message when none is sent.
EOF

issue "Checkout" "[Checkout] Free delivery rule does not match 'over ₹999' promise" medium P2 "area:checkout" <<'EOF'
**Bug ID:** `C31_FREE_DELIVERY_RULE` · **Module:** Checkout – Delivery fee

### Summary
The home page promises "Free delivery over ₹999", but the code gives free delivery at **₹999 and above**, and checks the threshold **after** the discount.

### Test data
| Case | Subtotal | Promo | Expected | Actual |
|---|---|---|---|---|
| 1 | ₹999 | — | Delivery charged (not over ₹999) | Free |
| 2 | ₹1,050 | SAVE10 → ₹945 | Confirm business rule (pre- or post-discount) | Evaluated after discount |

### Steps to reproduce
1. Build a cart with subtotal exactly ₹999 → go to Checkout → check the delivery fee.
2. Build a cart of ₹1,050 → apply `SAVE10` → go to Checkout → check the delivery fee.

### Expected result
Free delivery applied exactly as stated on the site ("over ₹999", i.e. `> 999`), with the pre/post-discount basis clearly defined.

### Actual result
Free delivery at `>= 999`; threshold evaluated on the discounted amount.

### Suggested fix
Change the comparison to `> 999` and confirm with the product owner which amount the rule uses.
EOF

# =====================================================================
# 5. LISTING (Shop)
# =====================================================================

issue "Listing" "[Listing] Search is case-sensitive" medium P2 "area:listing" <<'EOF'
**Bug ID:** `C32_SEARCH_CASE` · **Module:** Shop – Search

### Steps to reproduce
1. Open Shop (`/`).
2. Search `Kadai` → note the results.
3. Search `kadai`.
4. Search `KADAI`.

### Expected result
All three return the same products.

### Actual result
Only `Kadai` returns results; `kadai` and `KADAI` return nothing.

### Suggested fix
Compare lower-cased values (`name.toLowerCase().includes(q.toLowerCase())`).
EOF

issue "Listing" "[Listing] Sorting resets the category filter" medium P2 "area:listing" <<'EOF'
**Bug ID:** `C33_SORT_RESETS_FILTER` · **Module:** Shop – Sort and filter

### Steps to reproduce
1. Open Shop.
2. Select category **Cookware**.
3. Change Sort by to **Price, low to high**.

### Expected result
Category stays **Cookware**; Cookware products re-sorted by price.

### Actual result
Category resets to **All categories**; all products shown.

### Suggested fix
Keep filter and sort in one state object; changing one must not reset the other.
EOF

issue "Listing" "[Listing] Pagination repeats an item at the start of page 2 onwards" medium P2 "area:listing" <<'EOF'
**Bug ID:** `C34_PAGINATION_DUPLICATE` · **Module:** Shop – Pagination

### Steps to reproduce
1. Open Shop with **All categories**, sort **Featured**.
2. Note the last product on page 1.
3. Go to page 2; note the first product.
4. Repeat for page 2 → page 3.

### Expected result
Each page starts with the product after the previous page's last product; no duplicates.

### Actual result
Page 2 and later start one item early: the last product of the previous page is shown again.

### Suggested fix
Offset should be `(page - 1) * pageSize` (currently one less).
EOF

issue "Listing" "[Listing] Endless 'Loading products' spinner on empty results" medium P2 "area:listing" <<'EOF'
**Bug ID:** `C35_SPINNER_EMPTY` · **Module:** Shop – Empty state

### Steps to reproduce
1. Open Shop.
2. Search `zzzz` (or choose a category/search combination with no products).
3. Wait 30 seconds.

### Expected result
Spinner stops; empty-state message such as "No products found" with a way to clear filters.

### Actual result
"Loading products" spinner is shown indefinitely.

### Suggested fix
Treat an empty result as loaded: set `loading = false` and render the empty state when `results.length === 0`.
EOF

# =====================================================================
# TRACKING ISSUE
# =====================================================================
T_TITLE="[Tracking] Kettleworks — Customer-role defects (${TOTAL} bugs)"
T_BODY="Defects found while testing **Kettleworks** (${APP}) as a **Customer**.

| Severity | Meaning |
|---|---|
| critical | Security/data leak or wrong money amount |
| high | Core flow broken or incorrect data |
| medium | Functional issue with workaround |
| low | Cosmetic / copy |
"
for m in "Access and account" "Product page" "Cart" "Checkout" "Listing"; do
  T_BODY+=$'\n'"### ${m}"$'\n'"${TRACK[$m]}"
done
T_BODY+=$'\n'"${ENV_BLOCK}"

t_url=$(jq -r '.[] | select(.title|startswith("[Tracking] Kettleworks — Customer-role defects")) | .url' <<<"$ALL" | head -1)
if [[ -n "$t_url" ]]; then
  gh issue edit "$t_url" --title "$T_TITLE" --body "$T_BODY" >/dev/null; echo "Updated tracking: $t_url"
else
  gh issue create --repo "$REPO" --title "$T_TITLE" --label "tracking,role:customer" --body "$T_BODY"
fi
echo "Done: ${TOTAL} bugs."
