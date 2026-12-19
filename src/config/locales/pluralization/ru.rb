# frozen_string_literal: true

{
  ru: {
    i18n: {
      plural: {
        keys: %i[one few many other],
        rule: lambda do |count|
          return :other unless count.is_a?(Numeric)

          n = count.abs
          mod10 = n % 10
          mod100 = n % 100

          if n == n.to_i
            if mod10 == 1 && mod100 != 11
              :one
            elsif (2..4).cover?(mod10) && !(12..14).cover?(mod100)
              :few
            else
              :many
            end
          else
            :other
          end
        end
      }
    }
  }
}
