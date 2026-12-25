# frozen_string_literal: true

module SpecGuard
  # The name of one clause, as a tag writes it: `orders#I2`.
  Reference = Data.define(:capability, :clause_id)

  class Reference # :nodoc:
    CAPABILITY = /[\w-]+/
    CLAUSE_ID = /I[1-9]\d*/
    PATTERN = /\A(?<capability>#{CAPABILITY})#(?<clause_id>#{CLAUSE_ID})\z/

    # nil when the text is not in `<capability>#I<n>` form.
    def self.parse(text)
      match = PATTERN.match(text.to_s)
      match && new(capability: match[:capability], clause_id: match[:clause_id])
    end

    def self.parse!(text)
      parse(text) || raise(Error, "#{text.inspect} is not a clause: write `<capability>#I<n>`, such as orders#I2")
    end

    def to_s = "#{capability}##{clause_id}"
  end
end
