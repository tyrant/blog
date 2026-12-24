# frozen_string_literal: true

require 'rails_helper'

# Makes the free-book download link's token, sent in the landing page's
# thank-you email; Tokens::Validator checks it when the link is followed.
RSpec.describe Tokens::Generator do
  include ActiveSupport::Testing::TimeHelpers

  it 'makes a token the validator accepts' do
    expect(Tokens::Validator.execute(token: described_class.execute)).to be true
  end

  it 'lasts two months by default' do
    token = described_class.execute
    expiry = JWT.decode(token, Rails.application.secret_key_base, true, algorithm: 'HS256').first['exp']
    expect(Time.zone.at(expiry)).to be_within(5.seconds).of(2.months.from_now)
  end

  it 'stops being accepted once it expires' do
    token = described_class.execute(expiration_delay: 1.hour)
    travel_to(2.hours.from_now) do
      expect(Tokens::Validator.execute(token: token)).to be false
    end
  end

  it 'isn’t accepted if signed with another key' do
    forged = JWT.encode({ exp: 1.day.from_now.to_i }, 'not the app key', 'HS256')
    expect { Tokens::Validator.execute(token: forged) }.to raise_error(JWT::VerificationError)
  end
end
