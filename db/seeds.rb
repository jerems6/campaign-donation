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

# One blob per filename, keyed on the file's checksum. An unchanged file reuses
# its blob, which is what makes re-seeding a no-op; a file that has been swapped
# for a new image must not go on serving the old bytes, so the stale blob and
# every attachment pointing at it are purged first.
blob_for = lambda do |filename|
  path = image_dir.join(filename)
  checksum = Digest::MD5.file(path).base64digest
  existing = ActiveStorage::Blob.find_by(filename: filename)

  next existing if existing&.checksum == checksum

  if existing
    ActiveStorage::Attachment.where(blob_id: existing.id).delete_all
    existing.purge
  end

  ActiveStorage::Blob.create_and_upload!(
    io: path.open,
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
].map { |filename| blob_for.call(filename) }

# Rich bodies are authored per locale (D-05), never machine translated. Each one
# uses headings, lists, a quote and an embedded image so the Phase 5 renderer
# has every element it has to style.
english_body = <<~HTML
  <h4 class="MenuItemAbout-module__header___wpi2I">
    <span>About the Project</span>
  </h4>
  <div class="RichTextContent-module__rich-text-content___RmROb">
    <h2>From Pain, We Are Building Life</h2>
    <p>
      <strong>Help us build the Orange Garden in Israel</strong>
      <br> In memory of Shiri, Ariel, and Kfir Bibas, <br> and all the children of October 7.
    </p>
    <p>A place where children will run again. <br> Where families will heal. <br> Where a nation turns pain into life. </p>
    <h3>The land is ready. Now it’s up to us 🧡 <br>
    </h3>
    <figure>
      <img src="https://www.jgive.com/rails/active_storage/blobs/redirect/eyJfcmFpbHMiOnsibWVzc2FnZSI6IkJBaHBBeVViQ0E9PSIsImV4cCI6bnVsbCwicHVyIjoiYmxvYl9pZCJ9fQ==--efbcddaeda26c6825fff3a5ad786d6d0a3a55b54/%D7%94%D7%92%D7%9F%20%D7%94%D7%9B%D7%AA%D7%95%D7%9D%20(2560%20x%201440%20%D7%A4%D7%99%D7%A7%D7%A1%D7%9C)%20(1).jpg" id="1796" data-image="1796">
    </figure>
    <p>
      <i>Visualization: “The Orange Garden” plan – Izy Blank Landscape Architects</i>
    </p>
    <p>
      <br>
    </p>
    <blockquote>
      <p>
        <strong>The Orange Garden is planned to be established in the Gaza Envelope, on a site currently under evaluation in collaboration with our partners and the relevant authorities.</strong>
      </p>
      <p>Every contribution becomes something real - a tree rooted in the earth, a healing space for families and communities, a path of remembrance, and a lasting symbol of hope that will continue to grow for generations.</p>
    </blockquote>
    <h3>A Space for Healing, A Place for Everyone</h3>
    <p>
      <i>Designed with the principles of Nature Therapy and Zen healing, The Orange Garden is a bridge between memory and the future.</i>
    </p>
    <ul>
      <li>
        <b>The Healing Garden:</b> A specialized horticultural therapy space serving wounded veterans with PTSD and at-risk youth, healing the people through the land.
      </li>
      <li>
        <b style="font-size:16px;font-family:-apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Oxygen, Ubuntu, Helvetica Neue, Arial, sans-serif;">The Bibas Fruit Groves:</b>
        <span style="font-size:16px;font-family:-apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Oxygen, Ubuntu, Helvetica Neue, Arial, sans-serif;"> Planting the citrus trees Ariel and Shiri loved most, filling the air with the scent of blossoming Israel.</span>
      </li>
      <li>
        <b>The "Water of Life" Stream:</b> A flowing ecological stream inspired by Ariel’s love for water—a place for families to find peace.
      </li>
      <li>
        <b style="font-size:16px;font-family:-apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Oxygen, Ubuntu, Helvetica Neue, Arial, sans-serif;">The Children’s Wishing Wall:</b>
        <span style="font-size:16px;font-family:-apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Oxygen, Ubuntu, Helvetica Neue, Arial, sans-serif;"> A place where children from Israel and the Diaspora can place their prayers and dreams for a better future.</span>
      </li>
      <li>
        <b>Community &amp; Culture:</b> Outdoor classrooms, family picnic areas, and an amphitheater for gatherings that celebrate the Israeli spirit.
      </li>
    </ul>
    <h3>Why This Project Matters Now</h3>
    <p></p>
    <blockquote>
      <p>
        <strong>The Orange Garden is planned to be established in the Gaza Envelope, on a site currently being carefully evaluated in collaboration with the relevant authorities and partners. The plans and vision are ready, and we are now working to identify the place that will allow the garden to serve the communities most deeply connected to its story.</strong>
      </p>
      <p>Your contribution is more than a donation. It is a living bond with the land of Israel - orange trees that will bear fruit for decades, healing spaces for families and communities, paths where children can run freely and safely, and a lasting symbol of remembrance, hope, renewal, and the enduring spirit of Am Yisrael Chai.</p>
    </blockquote>
    <p>
      <i>"Every tree we plant is a victory. Every child’s laughter in this garden is our resilience."</i>
    </p>
    <figure>
      <img src="https://www.jgive.com/rails/active_storage/blobs/redirect/eyJfcmFpbHMiOnsibWVzc2FnZSI6IkJBaHBBOS9MQnc9PSIsImV4cCI6bnVsbCwicHVyIjoiYmxvYl9pZCJ9fQ==--7aa4bd766a5323236d455e8ef1d2bf9ce35cb4d8/BIBAS_2002_autoOrient_i.jpg" id="1508" data-image="1508">
    </figure>
    <p>We’re starting with a goal of <strong>₪5 million</strong> to build Phase 1 of the garden. <br> From there, we will continue to Phase 2 to complete the full vision. <br>
      <br>Every contribution today helps bring the garden to life - starting now&nbsp;🧡
    </p>
    <p>
      <b>Venatata</b> is Israel’s leading environmental-social movement, dedicated to healing society through nature. Since the outbreak of the war, we have led the "Admot Bracha" initiative, building hundreds of community healing spaces for displaced families and survivors.
    </p>
    <ul>
      <li>
        <b>Recipient of the 2023 Israel Earth Prize.</b>
      </li>
      <li>
        <b>The Model:</b> Connecting Man, Earth, and Community to create sustainable healing.
      </li>
    </ul>
    <h3>Leave Your Mark on Israel’s Future</h3>
    <p>
      <b>For Corporate or Foundation Partnerships:</b> Contact Dorielle Rimmer (CEO, Venatata): +972-54-2370949&nbsp;
    </p>
  </div>
  <div class="MenuItemAbout-module__charity-details____nfki">
    <div class="MuiBox-root mui-o019xz">
      <div class="MenuItemAbout-module__charity-info___tFFzV MuiBox-root mui-qzntp7">
        <h6>
          <span>Contact Info</span>
        </h6>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root mui-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>Email</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">info@venatata.org</span>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root mui-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>Phone Number</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">0528622966</span>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root mui-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>Website</span>
          </span>
          <a class="MenuItemAbout-module__info-text___zxsxI" href="http://www.venatata.org" target="_blank" rel="noopener noreferrer">http://www.venatata.org</a>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root mui-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>Organization Number</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">580689537</span>
        </div>
      </div>
      <div class="CharityDisclaimer-module__charity-disclaimer___Sujs1">
        <h6>Did you know?</h6>
        <p>Donations to this project may be tax-deductible in Israel, the U.S, the U.K and Canada, in accordance with our Terms of Use. All donor recommendations must align with our organization's charitable objectives and may be redirected as needed, based on our policy and Terms of Use.</p>
      </div>
    </div>
    <div class="MuiBox-root mui-rqimny">
      <a class="MuiButtonBase-root MuiButton-root MuiButton-jgiveLinkButton MuiButton-jgiveLinkButtonPrimary MuiButton-sizeMedium MuiButton-jgiveLinkButtonSizeMedium MuiButton-colorPrimary MuiButton-disableElevation mui-1ma4ywt" tabindex="0" data-button-style="link-button" target="_self" href="/new/en/ils/charity-organizations/2602">
        <span>Go to non-profit's page</span>
      </a>
    </div>
  </div>
HTML

hebrew_body = <<~HTML
  <h4 class="MenuItemAbout-module__header___wpi2I">
    <span>על הפרויקט</span>
  </h4>
  <div class="RichTextContent-module__rich-text-content___RmROb">
    <h2>הצטרפו עכשיו והיו ממקימי ׳הגן הכתום׳</h2>
    <h3>
      <br>
      <strong>לזכר שירי, אריאל וכפיר ביבס, <br>ולזכר כל ילדי ה-7 באוקטובר. </strong>
    </h3>
    <p></p>
    <p>אחרי שנתיים וחצי של כאב, טלטלה והתמודדות, <br>מגיע מיזם שמביא בשורה חדשה לישראל - <br>
      <strong>מקום של חיים, ריפוי ותקווה.</strong>
    </p>
    <p>אנחנו יוצאים לדרך עם הקמת&nbsp; <strong>הגן הכתום</strong>&nbsp;- <br>מרחב ראשון מסוגו בישראל שמחבר זיכרון, טבע ילדים וריפוי. <br>
    </p>
    <p>על פני&nbsp; <strong>20 דונם</strong>&nbsp;יוקם מרחב חי של טבע, מים, משחק, משפחה וריפוי - פתוח לכולם. </p>
    <p>מקום שבו ילדים ירוצו וישחקו, <br>משפחות יתכנסו יחד, <br>ואנשים יוכלו לעצור לרגע, לנשום ולהתחבר מחדש. </p>
    <p>מקום שיכלול גם מרחב מכבד לזכר כל ילדי השבעה באוקטובר - <br>כדי לזכור דרך החיים, האור והאהבה. </p>
    <h3>למען כל ילדי ישראל 🧡 <br>למען התיקון של כולנו. </h3>
    <p></p>
    <p>כדי שהגן יממש את מלוא הפוטנציאל שלו - <br>
      <b>אנחנו זקוקים לכם, אזרחי ישראל.</b>
    </p>
    <figure>
      <img src="https://www.jgive.com/rails/active_storage/blobs/redirect/eyJfcmFpbHMiOnsibWVzc2FnZSI6IkJBaHBBeVViQ0E9PSIsImV4cCI6bnVsbCwicHVyIjoiYmxvYl9pZCJ9fQ==--efbcddaeda26c6825fff3a5ad786d6d0a3a55b54/%D7%94%D7%92%D7%9F%20%D7%94%D7%9B%D7%AA%D7%95%D7%9D%20(2560%20x%201440%20%D7%A4%D7%99%D7%A7%D7%A1%D7%9C)%20(1).jpg" id="1796" data-image="1796">
    </figure>
    <p>
      <b>הדמיה מתוך ״הגן הכתום״&nbsp;</b>- תכנון: איזי בלנק אדריכלי נוף
    </p>
    <p></p>
    <h3>
      <b>מה יחכה לנו בגן הכתום?</b>
    </h3>
    <p>
      <strong>הגן הכתום יוקם בעוטף עזה</strong>, בשטח שנבחן בימים אלה. <br>גן שכל משפחה בישראל תוכל להגיע אליו,&nbsp; <b>לנשום, להתחבר, לזכור - ולהרגיש שכולנו יחד בונים משהו חדש.</b>
    </p>
    <p></p>
    <p>בגן הכתום יוקם מרחב חדשני וראשון מסוגו בישראל, שישלב בין טבע, משחק, ריפוי וזיכרון:</p>
    <p>🌿&nbsp; <strong>מתחם גינון טיפולי-קהילתי</strong>
      <br>מרחב ריפוי דרך הטבע והאדמה עבור הלומי קרב, בני הגיל השלישי, אנשים עם צרכים מיוחדים, נוער בסיכון וקהילות הזקוקות לצמיחה מחדש.
    </p>
    <p>🍊&nbsp; <strong>בוסתני פרי ומטעים</strong>
      <br>הליכה בין עצי פרי, ריחות וצמחייה, בהשראת הפירות ששירי ואריאל אהבו.
    </p>
    <p>💧&nbsp; <strong>הנחל האקולוגי</strong>
      <br>נחל זורם המלווה את המבקרים לאורך הגן, עם גשרי עץ קטנים, מים חיים וחוויית הליכה מרגיעה.
    </p>
    <p>🌱&nbsp; <strong>מרחב זיכרון לכל ילדי השבעה באוקטובר</strong>
      <br>פינה מכבדת ומלאת אור, לזכר הילדים שנלקחו מעולמנו.
    </p>
    <p>🧡&nbsp; <strong>האומגה הכתומה ומתקני המשחק</strong>
      <br>כי צחוק של ילדים הוא התשובה הכי חזקה לכאב.
    </p>
    <p>🌟&nbsp; <strong>קיר המשאלות</strong>
      <br>מקום שבו כל ילד וילדה בישראל יוכלו להשאיר משאלה, תפילה, תקווה או חלום.
    </p>
    <p>👨‍👩‍👧&nbsp; <strong>מרחבי פיקניק משפחתיים</strong>
      <br>פינות מפגש ירוקות ומזמינות, ליצירת זיכרונות חדשים תחת כיפת השמיים.
    </p>
    <p>🎭&nbsp; <strong>אמפיתיאטרון, כיתות חוץ ומרחבי תרבות</strong>
      <br>מקום למפגשים, הופעות, פעילות חינוכית וקהילתית.
    </p>
    <p>📚&nbsp; <strong>ספריית חוץ ומרחב השראה</strong>
      <br>פינות ישיבה מוצלות עם ספרי ילדים, שולחנות יצירה ומקום לדמיון לצמוח.
    </p>
    <p></p>
    <p>וזה רק חלק ממה שמתוכנן.</p>
    <p>הגן כולו ישלב מים, טרסות חקלאיות, שבילי הליכה, מרחבי משחק טבעיים, מטעים ופינות משפחה - <br>חוויית הליכה בתוך נוף ארץ ישראלי חי ומרפא. </p>
    <p>זה יהיה מקום שבו עם שלם יוכל להגיע, לגעת באדמה, לנשום מחדש ולהרגיש שיש גם אור אחרי השבר.</p>
    <h3>
      <strong>זהו פרויקט לאומי של אהבה, אחריות ותקווה.</strong>
      <br>
      <strong>ההזדמנות שלנו להשאיר חותם לדורות.</strong>
    </h3>
    <p>
      <b>
        <br>כל תרומה תומכת ישירות בהקמת הגן: </b>
      <br>כל עץ, כל שביל, כל פינה שתוקם -&nbsp; <b>יקרה רק בזכותכם.</b>
      <br>בואו נבנה יחד מקום בו הכאב הופך לריפוי של מדינה שלמה.
    </p>
    <h3>
      <strong>תרמו עכשיו והיו שותפים בהקמת הגן.</strong>
    </h3>
    <h3>
      <b>לזכרם - למען כולנו 🧡</b>
    </h3>
    <p></p>
    <figure>
      <img src="https://www.jgive.com/rails/active_storage/blobs/redirect/eyJfcmFpbHMiOnsibWVzc2FnZSI6IkJBaHBBOS9MQnc9PSIsImV4cCI6bnVsbCwicHVyIjoiYmxvYl9pZCJ9fQ==--7aa4bd766a5323236d455e8ef1d2bf9ce35cb4d8/BIBAS_2002_autoOrient_i.jpg">
    </figure>
    <h3>״ראינו את התכניות של הגן, ופשוט התחלנו לבכות״</h3>
    <p>כשעופרי ביבס ראתה לראשונה את התוכנית של הגן, <br>היא לא הצליחה לעצור את הדמעות. <br>
      <br>עופרי דיברה על מה שמזכיר לה הכי הרבה את שירי והילדים: <br>פיקניקים של שבת. <br>משפחה שיושבת יחד. <br>
      <br>ועל תמונה אחת שהיא לא מפסיקה לדמיין - <br>אריאל מתרוצץ בין העצים, <br>רץ למים, מטפס, נהנה מכל מה שהגן מציע. <br>
    </p>
    <p>
      <strong>יש חלומות שלא יתגשמו עבורם. <br>אבל אנחנו יכולים להגשים אותם דרך ילדי ישראל והדורות הבאים </strong>&nbsp;🧡
    </p>
    <figure>
      <img src="https://www.jgive.com/rails/active_storage/blobs/redirect/eyJfcmFpbHMiOnsibWVzc2FnZSI6IkJBaHBBN1kwQ0E9PSIsImV4cCI6bnVsbCwicHVyIjoiYmxvYl9pZCJ9fQ==--a5ed24a8dd67abadddf2ede7f23b0d932b97c3fa/%D7%94%D7%92%D7%9F%20%D7%94%D7%9B%D7%AA%D7%95%D7%9D%20(2560%20x%201440%20%D7%A4%D7%99%D7%A7%D7%A1%D7%9C)%20(8).jpg" id="1925" data-image="1925">
    </figure>
    <p>
      <b>שירי ואריאל ביבס עם עופרי ביבס ובנה.&nbsp;</b>מצד שמאל - ״קיר המשאלות״ בו כל ילד יוכל לבקש את משאלת ליבו
    </p>
    <p></p>
    <p>
      <b>עמותת וְנָטַעְתָּ</b>, מובילת הפרויקט, היא תנועה לאומית - סביבתית לריפוי החברה הישראלית דרך הטבע וחיבור לאדמה. העמותה מקימה מאות גינות טיפוליות במוסדות שיקום, חינוך ורווחה ונוטעת אלפי עצים ברחבי הארץ. מאז&nbsp; <b>ה-7 באוקטובר</b>, העמותה יצאה לדרך עם פרויקט ״אדמות ברכה״ להקמת מאות מרחבי ריפוי קהילתיים דרך הטבע ביישובי העוטף, הצפון ובלב קהילות שבנפגעו במלחמה.&nbsp; <b>ה</b>עמותה פועלת במודל:&nbsp; <b>אדם - אדמה - קהילה</b>&nbsp;- כל הפרויקטים תמיד מחברים בין בין אדם לאדם ובין אדם לאדמה. מתוך ידיעה והבנה עמוקה, שריפוי אדם במשבר, קשור באופן ישיר לריפוי ושיקום הקהילה והסביבה שהוא חלק ממנה.&nbsp;
    </p>
    <p>העמותה זוכת&nbsp; <b>Israel Earth Prize</b>&nbsp;לשנת 2023, עבור השפעתה החיובית על הסביבה וחברה בישראל.&nbsp; </p>
    <p>פרויקט ׳הגן הכתום׳ מתקיים בשיתוף פעולה מלא עם משפחת ביבס.</p>
    <p>לתמיכה של חברות וארגונים יש ליצור קשר:&nbsp; 054-2370949, דוריאל רימר, מנכ״לית עמותת ונטעת</p>
    <p></p>
  </div>
  <div class="MenuItemAbout-module__charity-details____nfki">
    <div class="MuiBox-root muirtl-o019xz">
      <div class="MenuItemAbout-module__charity-info___tFFzV MuiBox-root muirtl-qzntp7">
        <h6>
          <span>ליצירת קשר עם העמותה:</span>
        </h6>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root muirtl-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>אי-מייל</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">info@venatata.org</span>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root muirtl-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>מספר טלפון</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">0528622966</span>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root muirtl-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>כתובת אתר</span>
          </span>
          <a class="MenuItemAbout-module__info-text___zxsxI" href="http://www.venatata.org" target="_blank" rel="noopener noreferrer">http://www.venatata.org</a>
        </div>
        <div class="MenuItemAbout-module__info-row___EtRM0 MuiBox-root muirtl-ul0kop">
          <span class="MenuItemAbout-module__info-title___wPYFY">
            <span>מספר עמותה</span>
          </span>
          <span class="MenuItemAbout-module__info-text___zxsxI">580689537</span>
        </div>
      </div>
      <div class="CharityDisclaimer-module__charity-disclaimer___Sujs1">
        <h6>הידעת?</h6>
        <p>תרומות לפרויקט זה יתכן ויהיו מוכרות לצורכי מס בישראל, בארה"ב, בקנדה ובאנגליה, בהתאם לתנאי השימוש של האתר. כל המלצת תורם חייבת לעמוד במטרות הנתמכות של הארגון ועשויות להיות מנותבות מחדש בהתאם למדיניות שלנו ולתנאי השימוש.</p>
      </div>
    </div>
    <div class="MuiBox-root muirtl-rqimny">
      <a class="MuiButtonBase-root MuiButton-root MuiButton-jgiveLinkButton MuiButton-jgiveLinkButtonPrimary MuiButton-sizeMedium MuiButton-jgiveLinkButtonSizeMedium MuiButton-colorPrimary MuiButton-disableElevation muirtl-1ma4ywt" tabindex="0" data-button-style="link-button" target="_self" href="/new/he/ils/charity-organizations/2602">
        <span>עברו לדף העמותה</span>
      </a>
    </div>
  </div>
HTML

contents = [
  {
    locale: "en",
    title: "The Orange Garden",
    subtitle: "In memory of the Bibas family",
    video_url: "https://www.youtube.com/watch?v=cNy3jf0lptw",
    body: english_body
  },
  {
    locale: "he",
    title: "הגן הכתום",
    subtitle: "לזכר בני משפחת ביבס וילדי ה-7 באוקטובר",
    video_url: "https://www.youtube.com/watch?v=4Z_xXXR3ddU",
    body: hebrew_body
  }
]

# The five presets from D-10, in the order the form renders them (D-06).
tiers = [
  { amount_ils_minor:  18_000, label_en: "Plant a Tree of Life",         label_he: "נטיעת עץ" },
  { amount_ils_minor:  26_000, label_en: "Plant Two Trees",              label_he: "נטיעת שני עצים" },
  { amount_ils_minor:  36_000, label_en: "Plant 3 Trees 🧡 Most Chosen", label_he: "נטיעת 3 עצים - לזכרם 🧡 הכי נבחר" },
  { amount_ils_minor: 180_000, label_en: "Create a Children’s Space",    label_he: "בונים מרחב לילדים" },
  { amount_ils_minor: 500_000, label_en: "Builder of the Orange Garden", label_he: "בוני הגן הכתום" }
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
