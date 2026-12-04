# frozen_string_literal: true

require 'rails_helper'

describe AlertMailer do
  let(:user) { create(:user, email: 'user@wikiedu.org') }
  let(:article) { create(:article, title: 'Almost_deleted') }
  let(:course) { create(:course) }
  let(:admin) { create(:admin, email: 'admin@wikiedu.org') }

  describe '.send_alert_email' do
    let(:mail) { described_class.send_alert_email(alert, user) }
    let(:admin_mail) { described_class.send_alert_email(alert, admin) }

    context 'for an ArticlesForDeletionAlert' do
      let(:alert) do
        create(:alert, type: 'ArticlesForDeletionAlert',
                       article:, user:, course:)
        Alert.last
      end

      it 'delivers an email with relevant details to the recipient' do
        expect(Features).to receive(:email?).and_return(true)
        expect(mail.subject).to match(article.title)
        expect(mail.to).to eq([user.email])
      end

      it 'includes resolve link if the recipient is admin' do
        expect(Features).to receive(:email?).and_return(true)
        expect(admin_mail.to).to eq([admin.email])
        expect(admin_mail.body.encoded).to include('Resolve')
      end
    end
  end

  describe '#alert' do
    let(:mail) { described_class.alert(alert, admin) }
    let(:html) { Nokogiri::HTML(mail.body.encoded) }

    context 'for any alert' do
      let(:alert) { create(:alert, type: 'ArticlesForDeletionAlert', article:, user:, course:) }

      it 'sets the document language and title, for screen readers' do
        expect(html.at('html')['lang']).to eq('en')
        expect(html.at('head title').text).to eq(mail.subject)
      end

      it 'puts the content in the body, not the head' do
        expect(html.at('head h1')).to be_nil
        expect(html.at('body h1').text).to eq('Articles For Deletion Alert')
      end

      it 'marks layout tables as presentational' do
        expect(html.css('table').map { |table| table['role'] }).to all(eq('presentation'))
      end
    end

    context 'for an alert with a message and no user, like CheckTimelineAlert' do
      let(:alert) do
        Alert.create(type: 'CheckTimelineAlert', course:,
                     message: CheckTimelineAlert.default_message)
      end

      it 'renders the message' do
        expect(html.at('h2:contains("Message")')).to be_present
        expect(mail.body.encoded).to include(CheckTimelineAlert.default_message)
      end
    end

    context 'for an alert with nested details' do
      let(:details) do
        { 'heard_from' => { 'answer' => 'Colleague', 'additional' => nil },
          'why_here' => { 'answer' => 'Other', 'additional' => 'Curious' } }
      end
      let(:alert) { Alert.create(type: 'OnboardingAlert', user:, details:) }

      it 'renders labeled list items instead of a raw hash' do
        items = html.css('li').map { |li| li.text.squish }
        expect(items).to include('Heard from: Answer: Colleague', 'Answer: Colleague')
        expect(items).to include('Additional: Curious')
        expect(items).not_to include(a_string_matching(/Additional:\z/))
        expect(mail.body.encoded).not_to include('=&gt;')
      end
    end

    context 'for an AiSpikeAlert' do
      let(:sandbox_alert) do
        create(:ai_edit_alert, course:, user:,
                               details: { article_title: 'User:Student/sandbox' })
      end
      let(:mainspace_alert) do
        create(:ai_edit_alert, course:, user:, details: { article_title: 'Selfie' })
      end
      let(:alert) do
        AiSpikeAlert.create(course:, details: {
                              high_priority_alert_count: 2,
                              recent_priority_alert_ids: [sandbox_alert.id, mainspace_alert.id],
                              recent_alert_tally_by_type: { mainspace: 1, sandbox: 1, outline: 4 }
                            })
      end

      it 'links each priority AI edit alert by page title' do
        link = html.at("a[href$='/alerts_list/#{mainspace_alert.id}']")
        expect(link.text).to eq('Selfie')
        expect(link.parent.text.squish).to eq("#{user.username}: Selfie (Mainspace)")
        expect(html.at("a[href$='/alerts_list/#{sandbox_alert.id}']").text)
          .to eq('User:Student/sandbox')
      end

      it 'lists the tally by page type, most frequent first' do
        items = html.css('li').map { |li| li.text.squish }
        expect(items).to include('High priority alert count: 2')
        expect(items.grep(/\A(Outline|Mainspace|Sandbox): \d\z/).first).to eq('Outline: 4')
      end

      it 'uses the readable type name as the heading' do
        expect(html.at('h1').text).to eq('AI Spike Alert')
      end
    end
  end
end
