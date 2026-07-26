# frozen_string_literal: true

# Campaign authoring lives here — there is no admin UI (D-10). This file
# reproduces the Orange Garden campaign: goal ₪5,000,000, EN + HE title,
# subtitle, rich body, cover images and video link, and the five amount tiers.
#
# It must stay idempotent: `bin/rails db:seed` any number of times leaves
# exactly one campaign with two contents and five tiers. Deploys run it (D-12).
#
# Everything below uses locals and lambdas rather than constants so the file can
# be re-`load`ed in one process (the seeds spec does exactly that).

image_dir = Rails.root.join("db/seeds/images")

# Find-or-create one blob per filename. Re-seeding therefore reuses the same
# blob record, which keeps the body's action-text-attachment sgid stable.
blob_for = lambda do |filename|
  ActiveStorage::Blob.find_by(filename: filename) ||
    ActiveStorage::Blob.create_and_upload!(
      io: image_dir.join(filename).open,
      filename: filename,
      content_type: "image/jpeg",
      identify: false
    )
end

# Attach exactly the given blobs, in order, without duplicating on re-seed and
# without purging a blob we are about to re-attach.
sync_cover_images = lambda do |content, blobs|
  wanted_ids = blobs.map(&:id)
  attached_ids = content.cover_images.attachments.map(&:blob_id)

  blobs.reject { |blob| attached_ids.include?(blob.id) }
       .each { |blob| content.cover_images.attach(blob) }

  content.cover_images.attachments
         .reject { |attachment| wanted_ids.include?(attachment.blob_id) }
         .each(&:purge)
end

covers = %w[
  orange-garden-cover-1.jpg
  orange-garden-cover-2.jpg
  orange-garden-cover-3.jpg
].map { |filename| blob_for.call(filename) }

orchard = blob_for.call("orange-garden-orchard.jpg")

# Rich bodies are authored per locale (D-05), never machine translated. Each one
# uses headings, lists, a quote and an embedded image so the Phase 5 renderer
# has every element it has to style.
english_body = <<~HTML
  <h1>A garden where the desert used to be</h1>
  <p>Ten years ago this was sand and stone. Today four hundred families in the
  north-eastern Negev tend an orchard of pomegranate, olive, fig and date — and
  every tree in it was planted by someone, for someone.</p>
  <h2>What your donation plants</h2>
  <ul>
    <li>A sapling of a variety suited to the region's soil and water</li>
    <li>Drip irrigation for its first five years</li>
    <li>Agricultural care until the tree bears fruit</li>
    <li>A dedication plaque carrying the name you choose</li>
  </ul>
  <blockquote>My grandparents planted a tree for me the day I was born. This
  year I planted one for my granddaughter.</blockquote>
  <action-text-attachment sgid="#{orchard.attachable_sgid}" caption="The orchard, spring 2026"></action-text-attachment>
  <h2>Where the money goes</h2>
  <p>Eighty-four agorot of every shekel reach the ground as saplings, water
  lines and the wages of the growers who keep them alive. The remainder covers
  the nursery and the yearly survey that tells us which trees made it through
  the summer.</p>
HTML

hebrew_body = <<~HTML
  <h1>גן במקום שבו היה מדבר</h1>
  <p>לפני עשר שנים היו כאן רק חול ואבן. היום ארבע מאות משפחות בצפון־מזרח הנגב
  מטפלות במטע של רימון, זית, תאנה ותמר — וכל עץ במטע ניטע בידי מישהו, עבור מישהו.</p>
  <h2>מה נוטעת התרומה שלכם</h2>
  <ul>
    <li>שתיל מזן המתאים לאדמה ולמים של האזור</li>
    <li>מערכת השקיה בטפטוף לחמש השנים הראשונות</li>
    <li>טיפול חקלאי שוטף עד שהעץ נותן פרי</li>
    <li>שלט הקדשה הנושא את השם שתבחרו</li>
  </ul>
  <blockquote>סבא וסבתא שלי נטעו עבורי עץ ביום שבו נולדתי. השנה נטעתי עץ עבור
  הנכדה שלי.</blockquote>
  <action-text-attachment sgid="#{orchard.attachable_sgid}" caption="המטע, אביב 2026"></action-text-attachment>
  <h2>לאן הכסף הולך</h2>
  <p>שמונים וארבע אגורות מכל שקל מגיעות לקרקע — שתילים, קווי השקיה ושכרם של
  המגדלים ששומרים עליהם. היתרה מכסה את המשתלה ואת הסקר השנתי שמלמד אותנו אילו
  עצים שרדו את הקיץ.</p>
HTML

contents = [
  {
    locale: "en",
    title: "The Orange Garden",
    subtitle: "Help us plant 5,000 fruit trees across the Negev — and dedicate one to someone you love.",
    video_url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
    body: english_body
  },
  {
    locale: "he",
    title: "הגן הכתום",
    subtitle: "עזרו לנו לנטוע 5,000 עצי פרי ברחבי הנגב — והקדישו עץ לאדם היקר לכם.",
    video_url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
    body: hebrew_body
  }
]

# The five presets from D-10, in the order the form renders them (D-06).
tiers = [
  { amount_ils_minor:  18_000, label_en: "Plant a Tree of Life",          label_he: "נטיעת עץ חיים" },
  { amount_ils_minor:  26_000, label_en: "Adopt a Sapling for a Year",    label_he: "אימוץ שתיל לשנה" },
  { amount_ils_minor:  36_000, label_en: "Plant Two Trees",               label_he: "נטיעת שני עצים" },
  { amount_ils_minor: 180_000, label_en: "Plant a Grove of Ten Trees",    label_he: "נטיעת חורשה של עשרה עצים" },
  { amount_ils_minor: 500_000, label_en: "Dedicate a Row in the Orchard", label_he: "הקדשת שורה במטע" }
]

# Fallback rates so the app works with no network (D-04). Only ever written on
# first seed: once FetchExchangeRatesJob has refreshed a row, a later deploy's
# db:seed must not push it back to these stale values.
fallback_rates = { "ILS" => 1.0, "USD" => 3.72, "CAD" => 2.68, "GBP" => 4.71 }

campaign = nil

ActiveRecord::Base.transaction do
  campaign = Campaign.find_or_initialize_by(slug: "orange-garden")
  campaign.goal_ils_minor = 500_000_000 # ₪5,000,000
  campaign.accent_color = "#F5811F"     # the orange heart marker (D-11)
  campaign.save!

  contents.each do |attributes|
    content = campaign.campaign_contents.find_or_initialize_by(locale: attributes[:locale])
    content.assign_attributes(attributes.except(:locale))
    content.save!

    sync_cover_images.call(content, covers)
  end

  tiers.each_with_index do |attributes, position|
    tier = campaign.amount_tiers.find_or_initialize_by(position: position)
    tier.update!(attributes)
  end
  campaign.amount_tiers.where(position: tiers.size..).destroy_all

  fallback_rates.each do |currency, rate|
    rate_record = ExchangeRate.find_or_initialize_by(currency: currency)
    next if rate_record.persisted?

    rate_record.update!(rate_to_ils: rate, fetched_at: Time.current)
  end
end

unless Rails.env.test?
  puts "Seeded campaign #{campaign.slug}: " \
       "#{campaign.campaign_contents.count} locales, " \
       "#{campaign.amount_tiers.count} amount tiers, " \
       "#{ExchangeRate.count} exchange rates."
end
