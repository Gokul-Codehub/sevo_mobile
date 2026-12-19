# Pre Booking – manual end-to-end checklist (run on a real phone, build >= 29)

Setup: admin has made 3+ products pre-bookable; vendor admin account available; test customer with a saved address.

## A. Entry points
- [ ] Cart (Groceries tab) shows the maroon banner; tap opens Pre Booking browse.
- [ ] Sold-out pre-bookable product page shows **Notify me** and **Pre-book** side by side; Pre-book opens browse with that product already added.
- [ ] Cart shows **Groceries (n) | Pre-book (n)** tabs immediately (no late pop-in). No tabs if no pre-bookable products and basket empty.

## B. Browse and basket
- [ ] Products load with the normal card skeleton, then real cards (photo, price, size).
- [ ] + adds with the round-photo flight into **Review**; count and total on the bar update.
- [ ] Quantity can go well above stock (up to 99); 100th is refused politely.
- [ ] "Added (n)" strip at top shows photos with counts.

## C. Pre-book tab (review and place)
- [ ] Items listed like the cart; − / + and remove work; totals correct.
- [ ] "Add More" returns to browse and back keeps the basket.
- [ ] Press Place with nothing chosen: page scrolls to and highlights the first missing field (address, day, slot).
- [ ] Calendar enables only available days; same-day unavailable message correct; slots shown in 2 columns.
- [ ] Confirm sheet repeats address, day, slot, payment; "Change address" works.
- [ ] COD: success sheet, basket cleared, nav badge drops.
- [ ] Online: Razorpay opens; pay with test card; booking appears. Cancel/back out: no booking, basket kept.
- [ ] Kill the app right after paying: booking is still found later (known gap – report if missing).

## D. After booking
- [ ] Bookings & Orders > **Pre-bookings** pill (between All and Services) shows it under Active; All view shows it once.
- [ ] Card matches normal order card (photo, PRE-BOOKED tag, status chip, progress bar).
- [ ] Details page opens: timeline, items with photos, bill, address, payment.
- [ ] Vendor accepts: status changes in the app within ~10 s without leaving the page. Same for Move to slot, Fulfil, Reject (reason shown).
- [ ] After delivery order is created: only the order card shows (no duplicate), with PRE-BOOKED tag.

## E. Out-of-stock rescue
- [ ] Put a pre-bookable item in the cart, set its stock to 0 in Seller Hub, reopen Cart: sheet appears.
- [ ] Move to Pre-book: item leaves Groceries, appears in Pre-book at same qty, tab switches.
- [ ] Partial stock (want 5, 2 left): keeps 2, pre-books 3.
- [ ] Remove / Not now work; Proceed to Pay is blocked after Not now.

## F. Category scroll
- [ ] Pull past the end of a category: next category opens with the slide; last category does nothing.

## G. Edge cases
- [ ] No network on Place: friendly error, basket kept.
- [ ] Logged-out user opening Pre-book: asked to sign in, basket kept after.
- [ ] Rotate / background and return: state intact.
