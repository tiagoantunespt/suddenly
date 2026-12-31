export const Mark = ({ size = 26 }: { size?: number }) => (
  <svg width={size} height={size} viewBox="0 0 32 32" aria-hidden="true">
    <path
      d="M5 5.500 27 3v24.500L5 29.500z"
      fill="#ffd62e"
      stroke="#14121a"
      strokeWidth="2.400"
      strokeLinejoin="round"
    />
    <path d="M9 21.500V10.200l4.600 3.200h4.800L23 9.600v11.900a7 5 0 0 1-14 0z" fill="#14121a" />
    <circle cx="13.400" cy="18" r="1.900" fill="#fff" />
    <circle cx="18.600" cy="17.800" r="1.900" fill="#fff" />
  </svg>
)
