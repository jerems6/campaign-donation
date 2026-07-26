# frozen_string_literal: true

FactoryBot.define do
  factory :campaign_content do
    campaign
    locale { :en }
    title { "The Orange Garden" }
    subtitle { "Help us plant 5,000 fruit trees across the Negev." }
    video_url { "https://www.youtube.com/watch?v=aqz-KE-bpKQ" }
    body { "<h1>A garden where the desert used to be</h1><p>Ten years ago this was sand.</p>" }

    trait :english do
      locale { :en }
    end

    trait :hebrew do
      locale { :he }
      title { "הגן הכתום" }
      subtitle { "עזרו לנו לנטוע 5,000 עצי פרי ברחבי הנגב." }
      body { "<h1>גן במקום שבו היה מדבר</h1><p>לפני עשר שנים היו כאן רק חול ואבן.</p>" }
    end

    trait :with_cover_images do
      after(:build) do |content|
        Rails.root.glob("db/seeds/images/orange-garden-cover-*.jpg").sort.each do |path|
          content.cover_images.attach(
            io: path.open, filename: path.basename.to_s, content_type: "image/jpeg"
          )
        end
      end
    end
  end
end
